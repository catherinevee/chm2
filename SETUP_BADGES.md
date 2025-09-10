# Setting Up Dynamic Status Badges for CHM

This guide will help you configure dynamic status badges that reflect the actual build status, test coverage, and security status of your CHM project.

## Prerequisites

1. GitHub repository for CHM
2. Admin access to the repository
3. Accounts on external services (optional but recommended)

## Step 1: GitHub Actions Badge

The GitHub Actions badge is automatically available once you push the workflows to your repository.

1. Push the code to GitHub
2. The badge URL format is:
   ```
   https://github.com/YOUR_USERNAME/REPO_NAME/workflows/WORKFLOW_NAME/badge.svg
   ```
3. Replace placeholders in README.md:
   - `YOUR_GITHUB_USERNAME` with your GitHub username
   - `chm2` with your repository name (if different)

## Step 2: Code Coverage with Codecov

1. **Sign up for Codecov**:
   - Go to [codecov.io](https://codecov.io)
   - Sign in with GitHub
   - Authorize Codecov to access your repository

2. **Get your Codecov token**:
   - Navigate to your repository in Codecov
   - Go to Settings → General
   - Copy the Repository Upload Token

3. **Add token to GitHub Secrets**:
   - Go to your GitHub repository → Settings → Secrets and variables → Actions
   - Click "New repository secret"
   - Name: `CODECOV_TOKEN`
   - Value: [paste your token]

4. **Update badge URL**:
   - Replace `YOUR_CODECOV_TOKEN` in the badge URL with your actual token

## Step 3: Code Quality with CodeClimate

1. **Sign up for CodeClimate**:
   - Go to [codeclimate.com](https://codeclimate.com)
   - Sign in with GitHub
   - Add your repository

2. **Get your badge ID**:
   - Go to your repo in CodeClimate
   - Navigate to Repo Settings → Badges
   - Copy the badge ID from the Maintainability badge URL

3. **Update README**:
   - Replace `YOUR_CODECLIMATE_ID` with the actual ID

## Step 4: Security Scanning with Snyk

1. **Sign up for Snyk**:
   - Go to [snyk.io](https://snyk.io)
   - Sign in with GitHub
   - Import your project

2. **Enable badge**:
   - Snyk badges are automatically available once project is imported
   - No token needed for public repositories

## Step 5: Docker Hub Badge (Optional)

If you're publishing Docker images:

1. **Create Docker Hub repository**:
   - Go to [hub.docker.com](https://hub.docker.com)
   - Create a repository named `chm`

2. **Set up automated builds** (optional):
   - Link to GitHub repository
   - Configure build rules

3. **Update badge**:
   - Replace `YOUR_DOCKERHUB_USERNAME` with your Docker Hub username

## Step 6: Additional Security - GitHub Security Tab

1. **Enable Dependabot**:
   - Go to Settings → Security & analysis
   - Enable "Dependabot alerts"
   - Enable "Dependabot security updates"

2. **Enable Code scanning**:
   - Enable "Code scanning alerts"
   - The CodeQL workflow will run automatically

3. **Enable Secret scanning**:
   - Enable "Secret scanning"
   - Prevents accidental credential commits

## Badge Status Meanings

### Build Status
- **Green (passing)**: All CI/CD checks pass
- **Red (failing)**: One or more checks failed
- **Yellow (pending)**: Build in progress

### Code Coverage
- Shows percentage of code covered by tests
- Target: 80% or higher
- Updates after each test run

### Code Quality
- **A**: Excellent maintainability
- **B**: Good maintainability
- **C-F**: Needs improvement

### Security
- **No vulnerabilities**: Green
- **Low severity**: Yellow
- **High severity**: Red

## Troubleshooting

### Badge not updating?
1. Check if GitHub Actions are running
2. Verify tokens are correctly set
3. Clear browser cache
4. Wait 5-10 minutes for caches to update

### Coverage not showing?
1. Ensure tests are generating coverage reports
2. Check `coverage.xml` is being uploaded
3. Verify Codecov token is correct

### Security scan failing?
1. Review security alerts in GitHub Security tab
2. Update vulnerable dependencies
3. Fix or suppress false positives

## Local Testing

Before pushing, test locally:

```bash
# Run tests with coverage
cd chm
pytest tests/ --cov=. --cov-report=xml

# Check coverage percentage
coverage report

# Run security scan
bandit -r . -f json

# Run linting
flake8 .
mypy .
```

## Maintaining Badges

1. **Weekly**: Review Dependabot PRs
2. **Monthly**: Check code quality trends
3. **Quarterly**: Review and update security policies
4. **Annually**: Audit all integrations and tokens

## Badge Markdown Reference

```markdown
<!-- GitHub Actions -->
[![Build Status](https://github.com/USERNAME/REPO/workflows/CI%2FCD%20Pipeline/badge.svg)](https://github.com/USERNAME/REPO/actions)

<!-- Codecov -->
[![codecov](https://codecov.io/gh/USERNAME/REPO/branch/main/graph/badge.svg?token=TOKEN)](https://codecov.io/gh/USERNAME/REPO)

<!-- CodeClimate -->
[![Maintainability](https://api.codeclimate.com/v1/badges/ID/maintainability)](https://codeclimate.com/github/USERNAME/REPO/maintainability)

<!-- Snyk -->
[![Known Vulnerabilities](https://snyk.io/test/github/USERNAME/REPO/badge.svg)](https://snyk.io/test/github/USERNAME/REPO)

<!-- License -->
[![License](https://img.shields.io/github/license/USERNAME/REPO)](LICENSE)

<!-- Python Version -->
[![Python](https://img.shields.io/badge/python-3.9%20%7C%203.10%20%7C%203.11-blue)](https://www.python.org/)
```

## Next Steps

1. Push code to GitHub
2. Wait for first CI/CD run to complete
3. Set up external services (Codecov, CodeClimate, Snyk)
4. Update badge URLs with actual values
5. Monitor badge status regularly

---

**Note**: Dynamic badges require the repository to be public or have appropriate service integrations for private repositories (which may require paid plans).