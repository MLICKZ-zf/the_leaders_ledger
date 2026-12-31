# The Leader's Ledger

A private-membership web application for hosting and analyzing physical Tiny Leaders Cube drafts. The frontend source may be public; player data, draft pools and credentials are not repository content.

## Project status
Requirements baseline approved; Phase 2 database design underway. This package contains design documents only, not executable migrations or a deployed application.

- [Approved requirements and decision register](docs/requirements.md)
- [Database design — foundation and module contracts](docs/database-design.md)

## Development workflow
Database changes will be committed as numbered Supabase migrations. Test locally or in a dedicated test project before production deployment. Never commit database exports containing player information, service-role/secret keys, passwords, invitation tokens, or real event data. Only the frontend publishable key and public project URL are suitable for browser configuration.

Implementation order: identity and access → catalog and immutable cube versions → event and draft state → private pool ownership and deck registration → tournament → analytics. Each module includes security and integrity tests before deployment.
