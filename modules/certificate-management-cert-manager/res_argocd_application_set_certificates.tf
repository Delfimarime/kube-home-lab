resource "argocd_application_set" "certificates" {
  metadata {
    name      = "certificate-management"
    namespace = var.argocd.namespace
  }

  spec {
    go_template         = true
    go_template_options = ["missingkey=error"]

    generator {
      list {
        elements = local.charts
      }
    }

    template {
      metadata {
        name = "{{ .name }}"
      }

      spec {
        project = "default"

        source {
          repo_url        = "{{ .repo_url }}"
          path            = "{{ .path }}"
          target_revision = "{{ .revision }}"

          helm {
            values = "{{ .values }}"
          }
        }

        destination {
          server    = "https://kubernetes.default.svc"
          namespace = "{{ .namespace }}"
        }

        sync_policy {
          automated {
            prune     = true
            self_heal = true
          }

          sync_options = [
            "CreateNamespace=true",
            "ServerSideApply=true",
          ]
        }
      }
    }
  }
}
