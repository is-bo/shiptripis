"""The KYC gRPC server drops connections a database restart killed.

The server is long-lived; without `close_old_connections` before each call its
first query after a database restart fails on a dead socket and keeps failing.
"""

from __future__ import annotations

from unittest.mock import patch

import grpc
from django.test import SimpleTestCase

from apps.kyc.management.commands import runkycgrpc

COMMAND = "apps.kyc.management.commands.runkycgrpc"


def _handler(result="ok", error=None):
    calls = []

    def unary(request, context):
        calls.append(request)
        if error is not None:
            raise error
        return result

    return grpc.unary_unary_rpc_method_handler(unary), calls


class FreshDatabaseConnectionTests(SimpleTestCase):
    def wrap(self, handler):
        interceptor = runkycgrpc._FreshDatabaseConnection()
        return interceptor.intercept_service(lambda _details: handler, None)

    def test_close_old_connections_runs_before_and_after_the_call(self):
        handler, calls = _handler()
        wrapped = self.wrap(handler)
        with patch(f"{COMMAND}.close_old_connections") as close:
            assert wrapped.unary_unary("request", None) == "ok"
        assert calls == ["request"]
        assert close.call_count == 2

    def test_it_still_closes_old_connections_when_the_handler_raises(self):
        handler, _ = _handler(error=RuntimeError("kyc write failed"))
        wrapped = self.wrap(handler)
        with patch(f"{COMMAND}.close_old_connections") as close:
            with self.assertRaises(RuntimeError):
                wrapped.unary_unary("request", None)
        assert close.call_count == 2

    def test_missing_and_streaming_handlers_pass_through(self):
        assert self.wrap(None) is None
        streaming = grpc.stream_stream_rpc_method_handler(lambda request, context: ())
        assert self.wrap(streaming) is streaming
