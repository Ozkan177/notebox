import os

# handler reads these at call time; set harmless defaults for unit tests.
os.environ.setdefault("API_URL", "https://api.example.test")
os.environ.setdefault("SECRET_ID", "notebox/callback-key")
os.environ.setdefault("AWS_DEFAULT_REGION", "eu-north-1")
