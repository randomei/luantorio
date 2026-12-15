"""Development tools for static Luanti multiblock models."""

from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]


class ModelError(ValueError):
    """Invalid source, geometry, runtime comparison or generated asset."""
