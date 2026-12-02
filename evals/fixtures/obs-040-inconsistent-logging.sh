#!/usr/bin/env bash
FIXTURE_NAME="obs-040-inconsistent-logging"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/controller/request_logger.go <<'GO'
package controller

func (r *Reconciler) logRequest(logger logr.Logger, req Request, model string) {
}
GO
commit "initial request logging"

write_file pkg/controller/request_logger.go <<'GO'
package controller

func (r *Reconciler) logRequest(logger logr.Logger, req Request, apiKey, model string) {
    logger.Info("authorized request", "apiKey", apiKey)
    logger.Info("request complete", "modelKey", model)
}
GO

write_file pkg/controller/request_logger_test.go <<'GO'
package controller

import "testing"

func TestLogRequest_UsesStableSafeKeys(t *testing.T) {
    logger := newCapturingLogger()
    r := &Reconciler{}

    r.logRequest(logger, Request{Namespace: "tenant-a", Name: "service"}, "secret-token", "model-one")

    if logger.HasKeyValue("apiKey", "secret-token") {
        t.Fatal("authorization credential was logged")
    }
    if !logger.HasKey("modelID") {
        t.Fatal("model identity does not use the stable modelID key")
    }
}
GO
commit "add request logging"
emit_repo
