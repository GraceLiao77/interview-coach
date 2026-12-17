output "repository_url" {
  description = "The URL of the repository to push/pull Docker images"
  value       = aws_ecr_repository.server_repository.repository_url
}
