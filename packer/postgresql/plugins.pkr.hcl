packer {
  required_version = ">= 1.14.0, < 2.0.0"

  required_plugins {
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = "= 1.1.6"
    }

    googlecompute = {
      source  = "github.com/hashicorp/googlecompute"
      version = "= 1.2.9"
    }
  }
}
