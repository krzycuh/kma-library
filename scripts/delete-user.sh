#!/bin/bash

# KMA Library - Delete User Script
# Deletes one user account together with the data that belongs to it:
# shows what will be removed, asks for confirmation, then deletes in one transaction.
#
# Usage: ./scripts/delete-user.sh [email]
#
# Take a backup first (./scripts/backup-database.sh) - the deletion cannot be undone.

set -e  # Exit on error
set -u  # Exit on undefined variable
set -o pipefail

# ============================================
# Configuration
# ============================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DB_CONTAINER="kmalibrary-postgres-prod"

# Load environment variables
if [ -f "$PROJECT_ROOT/.env.production" ]; then
    source "$PROJECT_ROOT/.env.production"
else
    echo "Warning: .env.production not found, using defaults"
fi

DB_NAME="${POSTGRES_DB:-kmalibrary}"
DB_USER="${POSTGRES_USER:-kmalibrary}"

# ============================================
# Functions
# ============================================

error() {
    echo "ERROR: $1" >&2
}

# Runs the SQL given on stdin. Values go in as psql variables (:'email', :'uid'), never pasted into the SQL text.
run_sql() {
    docker exec -i "$DB_CONTAINER" psql -X -U "$DB_USER" -d "$DB_NAME" \
        -v ON_ERROR_STOP=1 -v email="$EMAIL" -v uid="${USER_ID:-}" "$@"
}

# ============================================
# Main Execution
# ============================================

EMAIL="${1:-}"
if [ -z "$EMAIL" ]; then
    read -rp "Email of the user to delete: " EMAIL
fi
if [ -z "$EMAIL" ]; then
    error "No email given"
    exit 1
fi

if [ "$(docker inspect -f '{{.State.Running}}' "$DB_CONTAINER" 2>/dev/null)" != "true" ]; then
    error "Database container '$DB_CONTAINER' is not running"
    exit 1
fi

# Find the account: id|role|number of other active admins
MATCHES=$(run_sql -At <<'SQL'
SELECT u.id || '|' || u.role || '|' ||
       (SELECT count(*) FROM users o WHERE o.role = 'ADMIN' AND o.is_active AND o.id <> u.id)
FROM users u
WHERE lower(u.email) = lower(:'email');
SQL
)

if [ -z "$MATCHES" ]; then
    error "No user with email '$EMAIL'"
    exit 1
fi
if [ "$(echo "$MATCHES" | wc -l)" -ne 1 ]; then
    error "More than one account matches '$EMAIL' (emails differing only by letter case) - resolve it by hand"
    exit 1
fi

IFS='|' read -r USER_ID USER_ROLE OTHER_ADMINS <<< "$MATCHES"

if [ "$USER_ROLE" = "ADMIN" ] && [ "$OTHER_ADMINS" -eq 0 ]; then
    error "'$EMAIL' is the only active administrator - give another account the ADMIN role first"
    exit 1
fi

echo ""
echo "===== Account to delete ====="
run_sql <<'SQL'
SELECT email, name, role, is_active, created_at FROM users WHERE id = :'uid'::uuid;

\echo 'Libraries owned by this user - DELETED with all their shelf items and loans,'
\echo 'also for the other members listed in other_members:'
SELECT l.name,
       (SELECT count(*) FROM library_members m WHERE m.library_id = l.id AND m.user_id <> l.owner_id) AS other_members,
       (SELECT count(*) FROM shelf_items s WHERE s.library_id = l.id) AS shelf_items,
       (SELECT count(*) FROM loans lo JOIN shelf_items s ON s.id = lo.shelf_item_id WHERE s.library_id = l.id) AS loans
FROM libraries l
WHERE l.owner_id = :'uid'::uuid
ORDER BY l.name;

\echo 'Other data:'
SELECT (SELECT count(*) FROM reading_entries r WHERE r.reader_id = :'uid'::uuid)
           AS reading_entries_deleted,
       (SELECT count(*) FROM library_members m JOIN libraries l ON l.id = m.library_id
         WHERE m.user_id = :'uid'::uuid AND l.owner_id <> m.user_id)
           AS memberships_in_others_libraries_deleted,
       (SELECT count(*) FROM books b WHERE b.created_by_user_id = :'uid'::uuid)
           AS catalog_books_kept_without_author;
SQL

echo "This cannot be undone. Type the email again to confirm:"
read -r CONFIRM
if [ "$(echo "$CONFIRM" | tr '[:upper:]' '[:lower:]')" != "$(echo "$EMAIL" | tr '[:upper:]' '[:lower:]')" ]; then
    echo "Confirmation does not match - nothing was deleted."
    exit 1
fi

DELETED=$(run_sql -At <<'SQL'
DELETE FROM users WHERE id = :'uid'::uuid RETURNING email;
SQL
)

if [ -n "$DELETED" ]; then
    echo "Deleted user $(echo "$DELETED" | head -n 1) and the data listed above."
else
    error "Nothing was deleted (the account disappeared in the meantime?)"
    exit 1
fi
