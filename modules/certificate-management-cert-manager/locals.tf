locals {
  release = "cert-pki"

  # The chart this module renders, published from this repository's own `helm/` tree rather than
  # owned by this module — so its values schema is the chart's and a second consumer is allowed.
  # A constant rather than an input: the only correct value is this one, and a caller able to
  # change it could only ever point an Application at a path that does not exist.
  chart_path = "helm/cert-pki"

  # `default` is issued from var.domain and is not in var.certificates — the variable refuses that
  # key. Everything downstream reads this map, so the wildcard is an ordinary entry from here on.
  certificates = merge(
    {
      default = {
        mode         = "mtls"
        dns_names    = ["*.${var.domain}"]
        duration     = var.default_certificate.duration
        renew_before = var.default_certificate.renew_before
      }
    },
    {
      for name, c in var.certificates :
      name => {
        mode = c.mode
        # An entry that names no hosts gets the obvious one. Nothing here should require a caller
        # to repeat the domain it already declared.
        dns_names    = length(c.dns_names) > 0 ? c.dns_names : ["${name}.${var.domain}"]
        duration     = c.duration
        renew_before = c.renew_before
      }
    },
  )

  mtls_certificates = {
    for name, c in local.certificates : name => c if c.mode == "mtls"
  }

  # Every Secret name this module publishes is decided here and then *told to* the chart, as
  # `secretName` on the object that produces it. That direction is the whole point: the chart no
  # longer has to derive a name this module then has to predict, so there is one definition of each
  # name instead of two that drift apart the first time either side is edited. The chart still
  # derives names for anyone installing it by hand; this module simply never relies on that.
  #
  # The shapes below are this module's own convention — `<release>-<what>-<kind>` — chosen so the
  # objects sort together and so a name says which release owns it. Changing one changes what
  # consumers reference, which is a migration, not an edit.
  ca_secret_names = {
    for name in ["server", "client"] :
    name => "${local.release}-${name}-ca"
  }

  certificate_secret_names = {
    for name, _ in local.certificates :
    name => "${local.release}-${name}-tls"
  }

  client_certificate_secret_names = {
    for name, _ in local.mtls_certificates :
    name => "${local.release}-${name}-client"
  }

  # The module resolves modes into shapes; the chart renders what it is given and has no notion of
  # "mtls". An entry carrying a `client` block is a pair — that presence *is* the mode, so there is
  # no second place where the two could disagree about what mtls means.
  #
  # The namespace is not among these values. Every namespaced object the chart renders takes the
  # release namespace, which is the generated Application's destination — set from var.namespace in
  # local.charts, the one place that decides it.
  cert_pki_values = yamlencode({
    # The Helm release name is whatever the generated Application ended up being called. Pinning
    # the prefix here means the names the chart still derives for itself — the throwaway Issuer
    # that bootstraps each authority — survive a rename of that Application, which would otherwise
    # show up as Argo CD deleting and recreating objects nobody meant to touch.
    fullnameOverride = local.release

    authorities = {
      server = {
        commonName = "${var.domain} server CA"
        duration   = var.authority.duration
        secretName = local.ca_secret_names["server"]
      }
      client = {
        commonName = "${var.domain} client CA"
        duration   = var.authority.duration
        secretName = local.ca_secret_names["client"]
      }
    }

    certificates = {
      for name, c in local.certificates :
      name => merge(
        {
          server = merge(
            {
              dnsNames   = c.dns_names
              duration   = c.duration
              secretName = local.certificate_secret_names[name]
            },
            c.renew_before == null ? {} : { renewBefore = c.renew_before },
          )
        },
        c.mode != "mtls" ? {} : {
          client = {
            # A client certificate names itself; there is no hostname to name. The subject is an
            # identity label — what authorizes it is the authority that signed it.
            commonName = "${name}.${var.domain}"
            duration   = c.duration
            # Short by default: cert-manager renews at two thirds of lifetime, which would leave
            # the expiry metric describing a certificate nobody has deployed — and a client
            # certificate is the one that lives on a laptop rather than in the cluster.
            renewBefore = coalesce(c.renew_before, "720h")
            secretName  = local.client_certificate_secret_names[name]
          }
        },
      )
    }

    trustBundle = {
      name        = var.trust_bundle.name
      authorities = var.trust_bundle.authorities
    }

    gateway = var.gateway_namespace == null ? null : {
      namespace = var.gateway_namespace
    }
  })

  # One static entry per chart, even at one entry.
  charts = [
    {
      name      = local.release
      repo_url  = var.git_repository.url
      path      = local.chart_path
      revision  = var.git_repository.revision
      namespace = var.namespace
      values    = local.cert_pki_values
    },
  ]
}
