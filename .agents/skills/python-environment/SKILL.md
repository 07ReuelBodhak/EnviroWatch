---
name: python-environment
description: Apply before running or changing Python project dependencies or environments.
---

# Python Environment

Inspect Python version, existing venv, manifests, and lockfiles first. Do not install packages without explicit user approval. After approval, create or reuse the project .venv and invoke its Python executable explicitly. Never install into global Python or modify system Python. Verify package support for the actual Python version before requesting installation. Preserve lockfiles and keep .venv ignored by Git.
