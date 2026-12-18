# Brief 3.2: the 11 services. 
locals {
  services = [
    "adservice",
    "cartservice",
    "checkoutservice",
    "currencyservice",
    "emailservice",
    "frontend",
    "loadgenerator",
    "paymentservice",
    "productcatalogservice",
    "recommendationservice",
    "shippingservice",
  ]
}

# 11 repositories: project-bedrock/<service> 
resource "aws_ecr_repository" "svc" {
  for_each = toset(local.services) # one repository per service name

  name                 = "project-bedrock/${each.key}"
  image_tag_mutability = "MUTABLE" # brief 2.2
  force_delete         = true      # lets terraform destroy remove repos that still hold images

  image_scanning_configuration {
    scan_on_push = true # brief 2.2: scan every pushed image
  }
}

# Keep only the last 10 images in each repository (brief 2.2, check IMG-01)
resource "aws_ecr_lifecycle_policy" "svc" {
  for_each   = aws_ecr_repository.svc # one policy per repository above
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}