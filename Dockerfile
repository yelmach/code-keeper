FROM python:3.12-slim

WORKDIR /app

COPY . /app

RUN python -m compileall .

CMD ["python", "-m", "http.server", "8080"]
