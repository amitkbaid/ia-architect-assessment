# Documentation-safe example values. Replace project/network values in the
# authenticated, gated image-build pipeline; do not commit production values.
build_project_id                     = "acme-platform-example"
image_project_id                     = "acme-platform-example"
network_project_id                   = "acme-network-example"
subnetwork                           = "projects/acme-network-example/regions/asia-south1/subnetworks/platform-shared-platform"
zone                                 = "asia-south1-a"
build_instance_service_account_email = "packer@acme-platform-example.iam.gserviceaccount.com"

# Always pin an exact public source image, never a moving family.
source_image             = "debian-12-bookworm-v20261014"
source_image_project_ids = ["debian-cloud"]

postgresql_major = 16
content_version  = "v20261124-1042-1"
build_id         = "build-0001"
source_commit    = "0123456789abcdef0123456789abcdef01234567"

machine_type           = "e2-standard-2"
disk_size_gb           = 20
image_storage_location = "asia"
