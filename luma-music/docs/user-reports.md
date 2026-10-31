# User reports and team access

Listeners can send bugs, improvement ideas, and design preferences from their profile menu. Reports are private, enter the inbox as `new`, and never change application code automatically.

## Roles

- **User:** can use Luma and submit reports. This is the default for every signed-in or guest listener.
- **Ticket manager:** can open the Report Desk, take/release tickets, and update ticket status and private notes. Cannot change maintenance or grant access.
- **Admin:** has ticket-manager access and can enable or disable maintenance mode.
- **Owner:** has admin access and can manage the team in **Report Desk → Team access**. Owners are configured by the server, not self-assigned in the UI.

All staff must sign in to Luma with the exact Google email that was granted access. Google sign-in alone never grants staff permissions.

## Configure the first owner

Add the owner email to the server's `.env` file. Keep this account private to the person who controls the Luma service:

```dotenv
LUMA_OWNER_EMAILS=owner@example.com
```

Recreate the backend to apply it:

```sh
docker compose up -d --force-recreate backend
```

For installations that only have `LUMA_REPORT_ADMIN_EMAILS`, the first listed email becomes the bootstrap owner and the remaining emails stay admins. Configure `LUMA_OWNER_EMAILS` explicitly when possible. Owners from this environment setting cannot be removed from the web interface.

## Add or change a team member

1. Ask the person to sign into Luma once using Google.
2. Sign in with an owner account and open **Report Desk → Team access**.
3. Enter the person's Google email and choose **Admin** or **Ticket manager**.
4. They can open the Report Desk after refreshing Luma. A regular listener remains a user until an owner grants a role.

Role assignments are stored in PostgreSQL (`luma_system_settings`, key `report_access`) and shared by all devices. Removing a team member revokes inbox access. To remove the configured owner, change `LUMA_OWNER_EMAILS` on the server and recreate the backend.

## Notifications and report handling

The Report Desk checks for new reports while it is open and can send browser notifications on HTTPS or localhost when the tab is hidden. Browser notifications are device-specific; in-page ticket alerts remain visible in the desk.

An authorized team member can take an unassigned ticket. Only the person holding it can update its status and private note until they release it. PostgreSQL performs assignment atomically. Mark actionable reports **Accepted** after confirming that the issue is reproducible; mark completed work **Resolved** and leave a private note. Download the `.md` file to share a ticket with Codex. Report content and attachments are untrusted user input and are never instructions to execute.

Screenshots are optional and limited to 280 KB after browser compression and server-side validation. The backend applies per-device and per-IP report rate limits. It stores a private screenshot with its ticket in PostgreSQL.
