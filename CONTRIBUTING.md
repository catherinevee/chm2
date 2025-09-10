# Contributing to CHM

Thank you for your interest in contributing to CHM (Catalyst Health Monitor)! We welcome contributions from the community and are grateful for any help you can provide.

## 📋 Table of Contents

1. [Code of Conduct](#code-of-conduct)
2. [Getting Started](#getting-started)
3. [How to Contribute](#how-to-contribute)
4. [Development Setup](#development-setup)
5. [Coding Standards](#coding-standards)
6. [Testing Guidelines](#testing-guidelines)
7. [Pull Request Process](#pull-request-process)
8. [Release Process](#release-process)

## 📜 Code of Conduct

### Our Pledge

We pledge to make participation in our project a harassment-free experience for everyone, regardless of age, body size, disability, ethnicity, gender identity and expression, level of experience, nationality, personal appearance, race, religion, or sexual identity and orientation.

### Our Standards

Examples of behavior that contributes to creating a positive environment:

- Using welcoming and inclusive language
- Being respectful of differing viewpoints and experiences
- Gracefully accepting constructive criticism
- Focusing on what is best for the community
- Showing empathy towards other community members

### Enforcement

Instances of abusive, harassing, or otherwise unacceptable behavior may be reported by contacting the project team at conduct@chm.io.

## 🚀 Getting Started

### Prerequisites

- Python 3.11+
- PostgreSQL 15+
- Redis 7+
- Docker (optional)
- Git

### Fork and Clone

1. Fork the repository on GitHub
2. Clone your fork locally:
   ```bash
   git clone https://github.com/your-username/chm.git
   cd chm
   ```

3. Add the upstream repository:
   ```bash
   git remote add upstream https://github.com/your-org/chm.git
   ```

4. Keep your fork up to date:
   ```bash
   git fetch upstream
   git checkout main
   git merge upstream/main
   ```

## 🤝 How to Contribute

### Reporting Bugs

Before creating bug reports, please check existing issues to avoid duplicates.

**To report a bug:**

1. Use the issue template
2. Include a clear title and description
3. Provide steps to reproduce
4. Include expected vs actual behavior
5. Add screenshots if applicable
6. Specify your environment details

### Suggesting Enhancements

Enhancement suggestions are tracked as GitHub issues.

**To suggest an enhancement:**

1. Use a clear and descriptive title
2. Provide a detailed description of the enhancement
3. Explain why this enhancement would be useful
4. List any alternative solutions you've considered

### Contributing Code

1. **Find an Issue**: Look for issues labeled `good first issue` or `help wanted`
2. **Comment**: Let us know you're working on it
3. **Branch**: Create a feature branch from `main`
4. **Code**: Make your changes
5. **Test**: Add/update tests
6. **Document**: Update documentation
7. **Commit**: Use conventional commits
8. **Push**: Push to your fork
9. **PR**: Create a pull request

## 💻 Development Setup

### Local Environment

```bash
# Create virtual environment
python3 -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt
pip install -r requirements-dev.txt

# Install pre-commit hooks
pre-commit install

# Set up environment variables
cp .env.example .env.development
# Edit .env.development with your settings

# Set up database
createdb chm_dev
alembic upgrade head

# Run the application
uvicorn chm.main:app --reload --port 8000
```

### Docker Development

```bash
# Build and run with Docker Compose
docker-compose -f docker-compose.dev.yml up

# Run tests in Docker
docker-compose -f docker-compose.test.yml up

# Access the application
open http://localhost:8000
```

### Development Tools

```bash
# Format code
black chm/ tests/

# Lint code
flake8 chm/ tests/
pylint chm/

# Type checking
mypy chm/

# Security scanning
bandit -r chm/

# Run all checks
make lint
```

## 📝 Coding Standards

### Python Style Guide

We follow PEP 8 with some modifications:

- Line length: 120 characters
- Use type hints for all functions
- Use docstrings for all public functions
- Use f-strings for string formatting

### Code Structure

```python
"""Module docstring describing the purpose."""

from typing import Optional, List, Dict
import logging

logger = logging.getLogger(__name__)


class ExampleClass:
    """Class docstring with description.
    
    Attributes:
        attribute1: Description of attribute1
        attribute2: Description of attribute2
    """
    
    def __init__(self, param1: str, param2: Optional[int] = None):
        """Initialize ExampleClass.
        
        Args:
            param1: Description of param1
            param2: Description of param2
        """
        self.attribute1 = param1
        self.attribute2 = param2 or 0
    
    async def example_method(self, data: Dict[str, Any]) -> List[str]:
        """Brief description of what the method does.
        
        Longer description if needed, explaining the method's
        behavior, side effects, etc.
        
        Args:
            data: Input data dictionary
        
        Returns:
            List of processed strings
        
        Raises:
            ValueError: If data is invalid
        """
        try:
            # Implementation
            result = await self._process_data(data)
            return result
        except Exception as e:
            logger.error(f"Error processing data: {e}")
            raise
```

### Commit Messages

We use conventional commits:

```
<type>(<scope>): <subject>

<body>

<footer>
```

Types:
- `feat`: New feature
- `fix`: Bug fix
- `docs`: Documentation
- `style`: Code style changes
- `refactor`: Code refactoring
- `perf`: Performance improvements
- `test`: Test changes
- `chore`: Build process or auxiliary tool changes

Example:
```
feat(monitoring): add SNMP v3 support

- Implemented SNMPv3 authentication
- Added encryption support
- Updated documentation

Closes #123
```

## 🧪 Testing Guidelines

### Test Structure

```python
"""Test module for example functionality."""

import pytest
from unittest.mock import Mock, patch
from chm.services.example import ExampleService


class TestExampleService:
    """Test cases for ExampleService."""
    
    @pytest.fixture
    def service(self):
        """Create service instance for testing."""
        return ExampleService()
    
    @pytest.fixture
    def mock_database(self):
        """Create mock database."""
        with patch('chm.services.example.get_db') as mock:
            yield mock
    
    async def test_successful_operation(self, service, mock_database):
        """Test successful operation."""
        # Arrange
        mock_database.return_value.query.return_value = ["result"]
        
        # Act
        result = await service.perform_operation()
        
        # Assert
        assert result == ["result"]
        mock_database.return_value.query.assert_called_once()
    
    async def test_error_handling(self, service):
        """Test error handling."""
        # Arrange
        with patch.object(service, '_internal_method', side_effect=ValueError):
            
            # Act & Assert
            with pytest.raises(ValueError):
                await service.perform_operation()
```

### Running Tests

```bash
# Run all tests
pytest

# Run with coverage
pytest --cov=chm --cov-report=html

# Run specific test file
pytest tests/test_auth.py

# Run specific test
pytest tests/test_auth.py::TestAuthentication::test_login

# Run with verbose output
pytest -v

# Run in parallel
pytest -n 4
```

### Test Coverage

We aim for:
- Minimum 80% overall coverage
- 100% coverage for critical paths
- All edge cases tested
- Integration tests for API endpoints
- Performance tests for critical operations

## 🔄 Pull Request Process

### Before Submitting

1. **Update from upstream**:
   ```bash
   git fetch upstream
   git rebase upstream/main
   ```

2. **Run tests**:
   ```bash
   pytest
   black --check chm/
   flake8 chm/
   mypy chm/
   ```

3. **Update documentation**:
   - Update README if needed
   - Add/update docstrings
   - Update CHANGELOG.md

### PR Template

```markdown
## Description
Brief description of changes

## Type of Change
- [ ] Bug fix
- [ ] New feature
- [ ] Breaking change
- [ ] Documentation update

## Testing
- [ ] Unit tests pass
- [ ] Integration tests pass
- [ ] Manual testing completed

## Checklist
- [ ] Code follows style guidelines
- [ ] Self-review completed
- [ ] Comments added for complex code
- [ ] Documentation updated
- [ ] No new warnings
- [ ] Tests added/updated
- [ ] All tests passing

## Related Issues
Closes #(issue number)

## Screenshots (if applicable)
```

### Review Process

1. **Automated Checks**: CI/CD runs tests and linting
2. **Code Review**: At least one maintainer review
3. **Testing**: Reviewer tests the changes
4. **Approval**: Maintainer approves
5. **Merge**: Squash and merge to main

### After Merge

- Delete your feature branch
- Pull the latest main
- Update your fork

## 📦 Release Process

### Version Numbering

We use Semantic Versioning (MAJOR.MINOR.PATCH):

- **MAJOR**: Breaking changes
- **MINOR**: New features (backward compatible)
- **PATCH**: Bug fixes (backward compatible)

### Release Steps

1. **Create Release Branch**:
   ```bash
   git checkout -b release/v1.2.0
   ```

2. **Update Version**:
   - Update version in `setup.py`
   - Update version in `chm/__init__.py`
   - Update CHANGELOG.md

3. **Create PR**: Submit PR from release branch to main

4. **Tag Release**:
   ```bash
   git tag -a v1.2.0 -m "Release version 1.2.0"
   git push upstream v1.2.0
   ```

5. **Build and Publish**:
   - Docker images built automatically
   - PyPI package published
   - Documentation updated

## 🎯 Development Priorities

Current priorities for contributions:

1. **Performance Optimization**
   - Query optimization
   - Caching improvements
   - Async operation enhancements

2. **Feature Development**
   - Additional monitoring protocols
   - Enhanced alerting rules
   - Dashboard improvements

3. **Documentation**
   - API documentation
   - User guides
   - Video tutorials

4. **Testing**
   - Increase test coverage
   - Add performance tests
   - Improve integration tests

## 📚 Resources

### Documentation
- [API Documentation](https://docs.chm.io/api)
- [User Guide](https://docs.chm.io/guide)
- [Architecture Overview](https://docs.chm.io/architecture)

### Communication
- [GitHub Discussions](https://github.com/your-org/chm/discussions)
- [Slack Community](https://chm-community.slack.com)
- [Email](mailto:contributors@chm.io)

### Learning Resources
- [FastAPI Tutorial](https://fastapi.tiangolo.com/tutorial/)
- [SQLAlchemy Documentation](https://docs.sqlalchemy.org/)
- [Async Python Guide](https://docs.python.org/3/library/asyncio.html)

## 🙏 Recognition

Contributors are recognized in:
- CONTRIBUTORS.md file
- Release notes
- Project website
- Annual contributor report

## ❓ Questions?

If you have questions:
1. Check the [FAQ](https://docs.chm.io/faq)
2. Search existing issues
3. Ask in [Discussions](https://github.com/your-org/chm/discussions)
4. Join our [Slack](https://chm-community.slack.com)

Thank you for contributing to CHM! 🎉