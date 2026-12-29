# Offline Python tool. The project is mounted at /workspace and the code runs from source (PYTHONPATH),
# so only the dependencies live in the image: rebuild it (make image) after changing requirements*.txt.
FROM python:3.12-slim
# libexpat: pyosmium reads OSM XML extracts with it.
RUN apt-get update && apt-get install -y --no-install-recommends libexpat1 && rm -rf /var/lib/apt/lists/*
COPY requirements.txt requirements-dev.txt /tmp/
RUN pip install --no-cache-dir -r /tmp/requirements.txt -r /tmp/requirements-dev.txt
WORKDIR /workspace
