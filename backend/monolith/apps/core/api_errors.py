"""Translate temporary Redis failures without bypassing a rate limit."""

import logging

from redis import exceptions as redis_errors
from rest_framework.response import Response
from rest_framework.views import exception_handler as drf_exception_handler, set_rollback

logger = logging.getLogger(__name__)


def exception_handler(exc, context):
    if isinstance(exc, (redis_errors.ConnectionError, redis_errors.TimeoutError)):
        set_rollback()
        logger.warning("Redis unavailable during API request")
        return Response(
            {"code": "service_busy", "detail": "The service is busy. Try again in a moment."},
            status=503,
            headers={"Retry-After": "30"},
        )
    return drf_exception_handler(exc, context)
