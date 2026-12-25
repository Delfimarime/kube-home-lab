# 029. The certificate controllers are external to this project

**Status:** accepted · **Scope:** platform · **Date:** 2026-12-25

**cert-manager and trust-manager are not provisioned here — an environment already runs them, and
this repository only declares the authorities, certificates and bundle they reconcile.**

## Decision

Neither controller, nor its CRDs, is installed by this project.
[`certificate-management-cert-manager`](../modules/certificate-management-cert-manager/README.md)
renders one `Application`, `cert-pki`, and takes no chart version for either.

It is platform-scoped because it adds to what every environment must already have.

## Context

The module installed both from their upstream charts, ahead of the chart declaring this lab's
certificates. That gave this repository ownership of two cluster-wide controllers whose lifecycle
is separate from the certificates it declares.

## Rationale

The controllers are a dependency this repository consumes, as it does PostgreSQL
([ADR 008](008-postgresql-is-external.md)). What is specific to this lab is the authorities and
what they sign, and that stays.

## Alternatives

- **Keep installing them.** Versions pinned here and nothing to install first, at the cost of this
  repository owning two controllers other workloads in the cluster may also depend on.
- **A flag that turns them off.** Both cases would need supporting, and an enable flag is what
  [ADR 020](020-one-root-module.md) avoids.
- **Remove the whole module.** Nothing would then declare the certificates
  [REQ-14](../requirements.md) asks for, or the bundle identity depends on.

## Consequences

- **Two more prerequisites**, and their namespace settings must agree with the module's
  `namespace`. Nothing checks that they do.
- **Their versions, upgrades and scraping belong to whoever installs them.** Nothing
  here collects certificate expiry metrics.
- **Whoever installs them through Argo CD inherits the `caBundle` drift.** cainjector rewrites it
  on their webhook configurations, so that `Application` needs `ignoreDifferences` with
  `RespectIgnoreDifferences=true`.
- **Applying this to an environment that ran the old shape deletes both controllers** unless the
  generated Applications are released first. `AGENTS.md` holds the procedure while it is live.
