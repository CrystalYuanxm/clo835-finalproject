# CLO835 Project 6 - web app (based on the course's assignment-1 Dockerfile)
#
# Ubuntu 26.04 ships Python 3.14 and protects the system Python (PEP 668),
# so dependencies go into a virtual environment.
FROM ubuntu:26.04

ENV DEBIAN_FRONTEND=noninteractive

# mysql-client removed: the app talks to MySQL through PyMySQL only
RUN apt-get update -y \
 && apt-get install -y --no-install-recommends \
      python3 python3-venv ca-certificates \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN python3 -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# Copy requirements first so this layer is cached when only app.py changes
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

EXPOSE 8080
CMD ["python3", "app.py"]
