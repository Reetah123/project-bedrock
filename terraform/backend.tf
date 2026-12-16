# Where Terraform keeps its state for REAL AWS (brief 2.1).
terraform {
  backend "s3" {
    bucket       = "bedrock-tfstate-altsoebar0260125"  # bedrock-tfstate-<student-id>
    key          = "project-bedrock/terraform.tfstate" # the file's path inside the bucket
    region       = "us-east-1"
    encrypt      = true # encrypt the state file at rest
    use_lockfile = true # lock while a run is in progress
  }
}