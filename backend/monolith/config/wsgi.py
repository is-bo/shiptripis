import gc
import os

from django.core.wsgi import get_wsgi_application

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings.prod")

application = get_wsgi_application()

# A request makes tens of thousands of short-lived objects. At the default
# threshold (700) Python stops dozens of times per request to look for cycles
# among them; at this one it rarely does, for a few megabytes per worker.
gc.freeze()
gc.set_threshold(50_000)
