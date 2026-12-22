output "argocd_access_aud" {
  description = "Access audience tag of the Argo CD app (for validating Cf-Access-Jwt-Assertion, if ever needed)."
  value       = cloudflare_zero_trust_access_application.app["deploy"].aud
}
