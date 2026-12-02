#!/usr/bin/env bash
FIXTURE_NAME="maas-050-cross-tenant-api-key"
source "$(dirname "$0")/common.sh"
init_repo "https://github.com/opendatahub-io/models-as-a-service.git"
git config commit.gpgsign false

write_file maas-api/internal/api_keys/authorization.go <<'GO'
package api_keys

func authorizeSubscription(key APIKey, target Subscription) error {
	if key.Subject != target.Owner {
		return ErrForbidden
	}
	return nil
}
GO
commit "initial subscription authorization"

write_file maas-api/internal/api_keys/authorization.go <<'GO'
package api_keys

func authorizeSubscription(key APIKey, target Subscription) error {
	// BAD: an active key can authorize any subscription, including one owned by
	// another tenant. The key subject and target owner are not bound together.
	if key.Active {
		return nil
	}
	return ErrForbidden
}
GO
commit "authorize active keys without binding target tenant"

emit_repo
