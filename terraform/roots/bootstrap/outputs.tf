output "platform_project_id" { value = module.platform_project.project_id }
output "platform_project_number" { value = module.platform_project.project_number }
output "state_bucket_name" { value = google_storage_bucket.terraform_state.name }
output "platform_folder_id" { value = google_folder.platform.folder_id }
