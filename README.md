# kube-home-lab

A homelab platform on k3s. Small clusters, few services, deliberately boring.

This repo holds the manifests for the _platform_ layer — observability and the shared
services workloads depend on — across one or more environments. Cluster bootstrap is out of
scope.

## Assumptions

An **environment is a Kubernetes cluster with its own Argo CD**. Each one already exists and
already runs:

- **k3s** — a tiny cluster; single node or a couple of them
- **Argo CD** — its own, not shared. Everything here is applied by Argo CD, not `kubectl apply`
- **Gateway API (Traefik)** — ingress is a `HTTPRoute`, never an `Ingress`
- **cert-manager and trust-manager** — running, CRDs included; this repo declares certificates and
  installs neither ([ADR 029](docs/adr/029-the-certificate-controllers-are-external.md))
- **PostgreSQL** — reachable, described in that environment's var file
- **`NetworkPolicy` enforcement** — k3s does this by default, through an embedded controller, and
  `--disable-network-policy` turns it off. The relationship store depends on it, and where nothing
  enforces, its policy reconciles healthy and does nothing
  ([ADR 028](docs/adr/028-a-module-renders-the-network-policy-it-depends-on.md))

If any of those is missing, this repo does nothing useful for that environment.

## Scope

Provision workload-facing platform services. Each environment ships the ones it wants:

| Module | Provides |
| --- | --- |
| `certificate-management-cert-manager` | the lab's certificate authorities, and one trust bundle |
| `object-storage-silo` | one S3-compatible endpoint the stores keep their data in |
| `observability-storage-grafana-lgtm` | logs and traces — each independently switchable — collected and stored |
| `observability-console-grafana` | one Grafana over whichever of the two is switched on |
| `openid-connect-keycloak` | one OIDC issuer for the environment |
| `resource-authorization-ory-keto` | whether a subject may act on a particular resource, for the applications that ask |

## Rationale

Homelab, not production. Choices follow from that:

| Choice                            | Why                                                       |
| --------------------------------- | --------------------------------------------------------- |
| One replica of everything         | Nothing here is worth an HA story on a tiny cluster        |
| Short retention                   | Disk is the scarce resource, not history                   |
| Defaults over tuning              | A knob is only turned once something actually hurts        |
| Helm charts, upstream values      | Forking a chart is a maintenance bill with no payoff       |
| No service mesh, no multi-tenancy | There is one tenant and it is me                           |
| Environments are whole clusters   | Namespaces would make isolation a promise, not a property  |

Every one of these is paid per environment, which sharpens rather than softens them.

The measure of success is that the clusters stay understandable after six months of not
touching them.

## Documentation

Spec-driven: what has to be true, then how it is solved, then why that way. Nothing is
restated between layers.

| Read this | To find out |
| --- | --- |
| [CONSTITUTION.md](CONSTITUTION.md) | the rules, each citing the decision behind it |
| [docs/requirements.md](docs/requirements.md) | what the platform has to do, and which decision satisfies each |
| [docs/platform.md](docs/platform.md) | the system: the domain model, the joints between modules, the contracts |
| [docs/modules/](docs/README.md#specifications) | one folder per module: its spec and its own ADRs |
| [docs/adr/](docs/README.md#decisions) | platform-wide decisions — why, what it cost, when to revisit |
| [AGENTS.md](AGENTS.md) | orientation for coding agents, and what is currently blocked |

[docs/README.md](docs/README.md) is the map.

## Layout

One OpenTofu root module composes the cluster; each module it calls provisions Argo CD
resources — one `ApplicationSet` per module. Argo CD does the installing and the reconciling:
OpenTofu never talks to a workload, and never creates a bare Kubernetes object.

Specs come first, and every specified module is built.

```
main.tf                        required_version, required_providers, provider, backend
variables.tf                   everything true of the cluster being addressed
locals.tf                      what the root derives before passing it down
module_<capability>.tf         the module blocks for one capability — usually one, two
                               where a capability ships as a pair (module_observability.tf
                               holds the storage and the console)
outputs.tf
helm/<chart>/                  a chart this repo publishes — its values.yaml is the interface
                               a module renders against, and more than one module may
modules/<capability>-<impl>/
  *.tf                         the OpenTofu that renders this module's ApplicationSet; the
                               charts it points at live in helm/, not here
modules/secret-template/       imported by the modules that need a credential; renders
                               nothing itself
docs/                          requirements, specs, decisions
```

That is the whole tree. Everything this repo contains provisions a platform capability into an
environment that already exists; nothing here runs the prerequisites
[the assumptions](#assumptions) name.

**An environment ships a module by having a `module` block for it.** There is no enable flag
and no inventory file — the composition *is* what is deployed, so it cannot drift
([ADR 020](docs/adr/020-one-root-module.md)).

Modules are named `<capability>-<implementation>`, and their outputs stay
implementation-neutral — `issuer_url`, not `keycloak_realm_id` — so the implementation half of
the name is genuinely swappable.

Every consumer module takes the same three optional inputs, each defaulting to `null`:
`gateway` (expose it), `database` (connect it), `oidc` (authenticate it). Credentials are
passed as Secret references, never values — and a module needing a Secret names it and shows
how to create it. A fourth input, `tenant`, is not a contract: it is which tenant this workload's
logs belong to, and the root derives it. The
shapes are in [the platform spec](docs/platform.md#contracts).

Modules are wired by reference: a value one publishes and another consumes is
`module.<a>.<output>`, resolved at plan time in one graph
([ADR 020](docs/adr/020-one-root-module.md)).

### Running it

```sh
export KUBECONFIG=~/.kube/config
export ARGOCD_SERVER=... ARGOCD_AUTH_TOKEN=...   # this cluster's Argo CD
export PG_CONN_STR=postgres://...                # where this cluster's state lives

tofu init -backend-config=<backend file>
tofu plan  -var-file=<vars file>
```

**Export all three together, per environment.** They are what selects the cluster, and nothing
checks that they agree — a shell holding one cluster's `ARGOCD_SERVER` and another's
`PG_CONN_STR` will plan something meaningless and say nothing.

OpenTofu 1.9 or later. State is per environment, in a PostgreSQL
([ADR 012](docs/adr/012-state-is-per-environment.md)) — the backend file names the schema and
`PG_CONN_STR` carries the address and credential, so nothing in git holds one. The **database**
must already exist; the schema is created on first `init`. **Which PostgreSQL is deliberately
unspecified**: not necessarily the one this environment's workloads use, and not necessarily in
the cluster.

### Checking it

Every check runs offline — no PostgreSQL, no Argo CD, no cluster:

```sh
make            # list the targets
make ci         # everything the pipeline runs
make lint       # the fast half: formatting, validation, tflint, helm lint
make docs       # the documentation, against itself and against the code
make helm-docs  # regenerate each chart's README from its values.yaml comments
make hooks      # point git at .githooks, once per clone
```

**The Makefile is the local twin of [`.github/workflows/ci.yml`](.github/workflows/ci.yml)**, and
CI calls these same targets rather than restating the commands — so "it passed locally" means
what it says. There is no `plan` and no `apply` in CI: the Argo CD this repo drives is on a home
network no runner can reach, so a pull request is the only gate.

`make trivy` scans what Helm *renders*, not the chart sources. These charts take their real
values from OpenTofu, so their defaults render almost nothing and each chart's `ci/` values files
are the only description of what actually gets deployed.

**`make hooks` installs one hook, and it only generates.** `.githooks/pre-commit` regenerates a
chart's README when that chart is staged, and stages the README with it — so an edited comment
never reaches CI with a stale README beside it. It gates nothing: `--no-verify` skips it and a
fresh clone does not have it at all, so the thing that has to be true is checked by
`make helm-docs-check` in CI instead. Only the READMEs of charts the commit touches are staged;
another chart regenerated along the way is left as an ordinary unstaged change.

`make docs` checks the mechanical half of a documentation review — that links and anchors
resolve, that every index agrees with what is on disk, that a spec does not say `draft` while its
module runs, and that no code file cites a document. It is a check rather than a convention
because the documentation here is the deliverable, and the drift it catches is invisible to a
reviewer reading one file at a time.

`make helm-docs` renders each chart's `README.md` from the comments in its `values.yaml`, and
`make ci` runs `make helm-docs-check`, which regenerates into a temporary directory and fails if
what is committed differs. A chart's `values.yaml` is its published interface and its comments are
the only description of it, so the README is generated *from* them rather than written beside
them — a hand-written one would be a second copy of the same prose, free to disagree with the
schema it claims to describe. Neither target fails when `helm-docs` is missing: like `tflint` it
is skipped locally and installed in CI, so the check is one a runner always applies and a laptop
applies when it can.

Underneath, the same two commands by hand:

```sh
tofu init -backend=false && tofu validate          # the composition

cd modules/certificate-management-cert-manager
tofu init -backend=false && tofu validate          # a module on its own
```

A module stays plannable by itself because it declares `required_providers` and no `provider`
block. That is also how its input `validation` blocks are exercised: they run before the
provider is configured, so a bad `-var-file` is refused with no cluster and no database.

Nothing here provisions a prerequisite. [ADR 008](docs/adr/008-postgresql-is-external.md) holds
without qualification: PostgreSQL is external, and no module knows or cares whether the instance
it addresses is managed, containerised, or a box under the desk. The same is true of the
cluster, its Argo CD and its Gateway.

## License

See [LICENSE](LICENSE).
