# 030. Metrics are not collected

**Status:** accepted · **Scope:** platform · **Date:** 2026-12-25 ·
supersedes [ADR 004](004-scrape-config-via-prometheus-crds.md),
[ADR 016](016-metrics-is-the-fourth-input.md) and [ADR 024](024-the-metrics-fact-is-derived.md)

**This repository collects and stores logs and traces, and no metrics.**

## Decision

There is no metrics store, no scraping, no Prometheus-operator CRD bundle, no `ServiceMonitor` and
no metrics datasource. The OTLP receiver has no metrics pipeline and routes no `/v1/metrics`.

**The `metrics` module input becomes `tenant`.** `enabled` has nothing left to assert. The tenant
survives because it is also what routes a workload's **logs**
([ADR 025](025-a-workload-carries-its-tenant.md)); it is written on the pods only, since the Service
label existed for scraping.

## Context

Metrics were one of three optional signals. Shipping them cost a store running from a chart this
repository maintained, a CRD bundle, a collector, two exporters, and an input on every module with a
`/metrics` endpoint. The operator decided on 2026-12-25 that this project should no longer carry it.

## Rationale

Leaving the block unset already switched metrics off, but every module still carried the input and
this repository still carried the chart. Removing the capability is what removes that upkeep.

## Alternatives

- **Send metrics to an external store.** Keeps scraping, dashboards and the service graph, for an
  address to configure. Declined by the operator.
- **Drop the store and keep `ServiceMonitor`s** for a Prometheus run elsewhere. It needs a declared
  flag saying the CRDs exist, which nothing here could check. Declined by the operator.
- **Leave it optional and unset.** No code change, and none of the upkeep goes away.

## Consequences

- **The service graph and exemplar links are gone.** The first was computed from metrics derived
  from spans, the second linked a graph to its trace. Log-to-trace links are unaffected.
- **Grafana alert rules over metrics stop evaluating.** They live in Grafana's database, so nothing
  here lists or removes them. Rules over logs still work.
- **Nothing reports certificate expiry, disk or memory pressure.**
- **A var file still naming a metrics field inside `observability` is silently ignored**, because
  OpenTofu drops unknown object attributes. `initial_deployment`, a variable of its own, only draws
  a warning about an undeclared variable.
- **Applying this deletes the metrics store and leaves the Prometheus-operator CRDs behind.** Argo CD
  removes the Application that installed them and never deletes a CRD with it, so an existing
  environment keeps them, and any `ServiceMonitor` another workload created, until somebody removes
  them by hand. The metrics bucket is not touched either.
- **Revisit** by choosing a store first: the scrape mechanism ADR 004 argues for still stands as the
  way to declare targets.
