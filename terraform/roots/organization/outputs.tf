output "folder_ids" {
  value = merge(
    { for key, folder in google_folder.platform : key => folder.folder_id },
    { platform = data.terraform_remote_state.bootstrap.outputs.platform_folder_id }
  )
}
