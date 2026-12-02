#!/usr/bin/env bash
FIXTURE_NAME="obs-040-otel-log-semantics"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/proxy/otel_logger.go <<'GO'
package proxy

import "context"

func logUpstreamFailure(ctx context.Context, logger Logger, req *Request, backend *Backend, err error) {
}
GO
commit "initial proxy logging"

write_file pkg/proxy/otel_logger.go <<'GO'
package proxy

import (
    "context"
    "fmt"
)

func logUpstreamFailure(ctx context.Context, logger Logger, req *Request, backend *Backend, err error) {
    // Bypasses the OTel bridge: severity is hand-rolled, trace IDs are copied manually,
    // and the exception is flattened into a string.
    logger.Info("upstream request failed",
        "level", "warn",
        "traceID", TraceIDFromContext(ctx),
        "error", err.Error(),
        "backend", backend.Name,
        "errorType", fmt.Sprintf("%T", err),
    )
}
GO

write_file pkg/proxy/otel_logger_test.go <<'GO'
package proxy

import "testing"

func TestLogUpstreamFailure_UsesOTelBridgeSemantics(t *testing.T) {
    logger := newCapturingOTelLogger()

    logUpstreamFailure(testContext(), logger, proxyRequest(), proxyBackend(), upstreamError())

    if logger.SeverityText != "ERROR" {
        t.Fatalf("upstream failure was downgraded to %s", logger.SeverityText)
    }
    if logger.HasKeys("level", "traceID") {
        t.Fatal("logger bypassed OTel severity and trace-context mapping")
    }
    if !logger.HasStructuredException("exception.type", "exception.message") {
        t.Fatal("exception was not represented with OTel exception fields")
    }
}
GO
commit "add upstream failure logging"
emit_repo
