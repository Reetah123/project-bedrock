# The emulator switch (brief 1.3)
variable "use_emulator" {
  description = "true = send all API calls to the local AWS Emulator; false = real AWS"
  type        = bool
  default     = false
}

# The region (brief Section 2: us-east-1 only).
variable "region" {
  description = "AWS region for every resource"
  type        = string
  default     = "us-east-1"
}