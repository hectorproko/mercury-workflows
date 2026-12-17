# Phase 8: Production-ready n8n

No Terraform changes: uses phase-7-aks-hardening.
Changes in mercury-gitops/apps/base/customer1/ (PR "Phase 8: production-grade n8n"):
- namespace.yaml: pod-security.kubernetes.io/enforce: restricted
- deployment.yaml: runAsNonRoot, seccomp RuntimeDefault, readOnlyRootFilesystem,
  drop ALL capabilities, emptyDir /tmp and /home/node/.cache, requests/limits, probes
- network-policy.yaml: CiliumNetworkPolicy (in: traefik:3008; out: customer1-db:5432, DNS, world:443)
