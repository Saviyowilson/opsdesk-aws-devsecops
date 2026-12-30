terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-west-2"
}


resource "aws_sns_topic" "alerts" {
  name = "opsdesk-alerts"
}

resource "aws_cloudwatch_metric_alarm" "cpu" {
  for_each = var.instances

  alarm_name          = "OpsDesk-${each.key}-HighCPU"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 80

  dimensions = {
    InstanceId = each.value
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_dashboard" "opsdesk" {
  dashboard_name = "OpsDesk"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6

        properties = {
          metrics = [
            for name, id in var.instances :
            ["AWS/EC2", "CPUUtilization", "InstanceId", id, {
              label = name
            }]
          ]
          region = "us-west-2"
          period = 300
          stat   = "Average"
          view   = "timeSeries"
          title  = "EC2 CPU Utilization"
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/RDS", "DatabaseConnections",
            "DBInstanceIdentifier", "opsdesk-db"]
          ]
          region = "us-west-2"
          period = 300
          stat   = "Average"
          view   = "timeSeries"
          title  = "RDS Database Connections"
        }
      }
    ]
  })
}
