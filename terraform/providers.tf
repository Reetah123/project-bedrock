# Which Terraform and AWS provider versions this code needs.
terraform {
  required_version = ">= 1.11" #brief 4.1: Terraform 1.11 or later
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0"
    }
  }
}

locals {
  emulator_endpoint = "https://127.0.0.1:9297" # the emulator's address (brief 1.2)
  emulator_dir      = pathexpand("~/.aws/emulator/9297")
}

provider "aws" {
  region = var.region

  # Brief Section 2: every resource gets this tag automatically
  default_tags {
    tags = {
      Project = "barakat-2026-capstone"
    }
  }

  # Emulator-only settings (brief 1.3).
  # "condition ? value : null": null means "not set at all", so on real AWS
  # these lines effectively disappear and the provider behaves normally.
  custom_ca_bundle            = var.use_emulator ? "${local.emulator_dir}/ca.pem" : null
  shared_credentials_files    = var.use_emulator ? ["${local.emulator_dir}/emulator_credentials"] : null
  skip_credentials_validation = var.use_emulator ? true : null
  skip_metadata_api_check     = var.use_emulator ? true : null
  skip_region_validation      = var.use_emulator ? true : null

  # Brief 1.3: "Use a dynamic endpoints block" (check EMU-02).
  # for_each = [1] builds the block once; for_each = [] builds it zero times.
  dynamic "endpoints" {
    for_each = var.use_emulator ? [1] : []
    content {
      ec2            = local.emulator_endpoint
      eks            = local.emulator_endpoint
      ecr            = local.emulator_endpoint
      elasticache    = local.emulator_endpoint
      iam            = local.emulator_endpoint
      secretsmanager = local.emulator_endpoint
      sts            = local.emulator_endpoint
    }
  }
}