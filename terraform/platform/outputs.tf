output "firebase_hosting_site_id" {
  description = "Firebase Hosting site ID (also the App Hosting backend ID)."
  value       = google_firebase_hosting_site.default.site_id
}

output "firebase_web_app_id" {
  description = "Firebase Web App ID."
  value       = google_firebase_web_app.default.app_id
}

output "app_hosting_backend" {
  description = "App Hosting backend resource name."
  value       = google_firebase_app_hosting_backend.default.name
}
