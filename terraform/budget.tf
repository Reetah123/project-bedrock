# Brief 2.2 + Section 2: alert at 80% of $20/month. An alert, not a cap (check INF-08).
resource "aws_budgets_budget" "bedrock" {
  count = var.use_emulator ? 0 : 1 # brief 1.3/2.2: the emulator doesn't support Budgets

  name         = "bedrock-budget"
  budget_type  = "COST"
  limit_amount = "20"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Brief: "filtered to the tag Project$barakat-2026-capstone"
  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Project$barakat-2026-capstone"]
  }

  # Brief: "email notification at 80% of actual spend"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL" # actual spend, not forecast
    subscriber_email_addresses = [var.budget_email]
  }
}