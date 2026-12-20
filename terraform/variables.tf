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

# Where budget alerts go (brief 2.2). No default: the value is supplied at run time,
# so that my email address isn't written into a public repo. Marked sensitive so it
# never appears in plan output or in the PR plan comment.
variable "budget_email" {
  description = "Email address for the bedrock-budget 80% alert"
  type        = string
  sensitive   = true
}