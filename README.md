# redmine_issue_reminder 🔔

> A Redmine plugin that sends email reminders to assignees of open issues — from the admin panel, directly from the issue, or automatically via cron with built-in configuration.

[![Ruby](https://img.shields.io/badge/Ruby-2.7%2B-red?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Redmine](https://img.shields.io/badge/Redmine-5.x-blue?logo=redmine&logoColor=white)](https://www.redmine.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](https://github.com/flitz-svg/redmine_issue_reminder/pulls)

---

## What is redmine_issue_reminder?

`redmine_issue_reminder` is a Redmine plugin that notifies users by email about their open assigned issues, reminding them to take action.

| Mode | Description |
|------|-------------|
| **Admin panel** | Filter issues by project, status, and days without activity, then send bulk reminders |
| **Per issue** | Button on the issue view to send a one-off reminder to the assignee |
| **Automatic (cron)** | Schedulable rake task that sends every N hours without manual intervention, configurable from the admin panel |

---

## Features

- ✅ **Admin panel** — accessible from the Redmine Admin menu
- ✅ **Advanced filters** — by project, status, and days of inactivity
- ✅ **Per-issue button** — visible to admins, the issue author, the assignee and any role with the *Send issue reminders* permission
- ✅ **Grouped by user** — one email per assignee containing all their issues
- ✅ **Rake task** — integrates with cron or any scheduler
- ✅ **Built-in configuration** — on/off toggle, sending frequency, inactivity days, and filters saved from *Admin → Plugins → Configure*
- ✅ **Configurable frequency** — every 1, 2, 3, 4, 6, 8, 12 or 24 hours from a chosen start time, changeable without touching the crontab
- ✅ **Translations** — English, Spanish and German (emails use the recipient's Redmine language, falling back to English)
- ✅ **Color-coded emails** — issues with a due date are flagged by it (overdue, due soon, on track) and issues without one by days without activity (30+ days, 7+ days, recent), using Redmine's default colors and sorted by urgency
- ✅ **Audit log** — every reminder email is recorded in `log/issue_reminder_audit.log`; the rake task prints its progress to standard output

---

## Requirements

- Redmine **5.x or higher**
- Ruby **2.7+**
- Outgoing email configured in Redmine (*Administration → Settings → Email notifications*)

---

## Installation

```bash
# 1. Clone the plugin into your Redmine plugins directory
cd /path/to/redmine/plugins
git clone https://github.com/flitz-svg/redmine_issue_reminder.git

# 2. Restart Redmine
touch /path/to/redmine/tmp/restart.txt
# or depending on your server:
# sudo systemctl restart redmine
# sudo service apache2 restart
```

---

## Usage

### Per-project setup

Reminders work per project:

1. **Enable the project module** *Issue reminders* (Project → Settings → Modules).
   Only projects with the module take part (automatic reminders, button, summary).
2. **Who may send reminders:** give the permission **Send issue reminders** to the roles
   that should see the button (*Administration → Roles and permissions → Issue reminders*).
3. **Who receives the summary:** give the permission **Receive issue reminder summary** to
   the roles that oversee the project (e.g. team leads). Each recipient gets one summary
   that only covers the projects where their role has it. Administrators are not included
   automatically.
4. **Rules:** in the plugin settings, set the defaults (days without activity, trackers,
   statuses) and, if needed, override days / trackers / excluded statuses per project.

### Admin panel

The **Issue Reminders** option appears in the **Administration** menu.

1. Select one or more projects (optional)
2. Select the issue statuses to include (optional)
3. Set the minimum number of days without activity (optional)
4. Check the issues you want to include
5. Click **Send reminders**

### Per-issue button

From an issue's detail view, the **Send reminder** button sends an email to the issue's assignee. It is visible to:

- Administrators
- The issue author
- The issue assignee
- Users whose role in the project has the **Send issue reminders** permission. Use this
  to let a team follow up on open issues it did not create.

The button is only shown to users who are allowed to use it, and only for issues
that can be reminded at all: open, assigned to an active user with an email
address, in a project with the *Issue reminders* module, and matching that project's
trackers / statuses (the automatic rule without the days condition). The server
enforces the same rules. Manual reminders name the sender in the email.

### Rake task (manual)

```bash
cd /path/to/redmine
bundle exec rake redmine:issue_reminder:send RAILS_ENV=production
```

---

## Automatic reminders with cron

### 1. Configure the behavior from Redmine

Go to **Administration → Plugins → Redmine Issue Reminder → Configure** and set:

- **Enable automatic reminders** — on/off toggle
- **Sending frequency** — every 1, 2, 3, 4, 6, 8, 12 or 24 hours, or *on every cron run* (default, the cron schedule decides)
- **Time of the first send** — anchor for the schedule; e.g. every 6 hours from 08:00 sends at 02:00, 08:00, 14:00 and 20:00 (server time)
- **Defaults for all projects:**
  - **Days without activity** — how many days must pass with no activity (comment, status,
    assignee or any field change) before a reminder is sent (default: 1)
  - **Trackers** — limit reminders to certain trackers (empty = all)
  - **Statuses** — limit reminders to certain statuses (empty = all open)
  - **Excluded statuses** — never reminded (e.g. *On hold*); statuses created later are
    included unless excluded here
- **Rules per project** — one row per project with the module enabled: override days,
  trackers and excluded statuses (empty = use the defaults)
- **Summary email** — sent after each automatic run to the users with the *Receive issue
  reminder summary* permission (per project, see above), grouped by project and tracker;
  optionally also to named users who get a combined summary of all projects, and also
  when nothing was due

Each person gets **one email per run** listing all of their due issues.

The rake task respects this configuration — if disabled, it does nothing even if the cron fires.

### 2. Schedule the cron on the server

Edit the crontab of the user that runs Redmine (`redmine`, `www-data`, etc.):

```bash
crontab -e
```

**Recommended — let the plugin control the frequency** (any option other than *on every cron run*). The cron runs hourly and the task only sends on the scheduled hours, so you can change the frequency from Redmine without editing the crontab. The settings page shows this exact line with your installation path:

```cron
0 * * * * cd /path/to/redmine && bundle exec rake redmine:issue_reminder:send RAILS_ENV=production >> /var/log/redmine_reminder.log 2>&1
```

To send outside the schedule (e.g. for testing), add `FORCE=1` to the command.

**Legacy — the cron decides** (frequency set to *on every cron run*); every execution sends:

```cron
# Every day at 8:00 AM
0 8 * * * cd /path/to/redmine && bundle exec rake redmine:issue_reminder:send RAILS_ENV=production >> /var/log/redmine_reminder.log 2>&1

# Monday through Friday at 9:00 AM
0 9 * * 1-5 cd /path/to/redmine && bundle exec rake redmine:issue_reminder:send RAILS_ENV=production >> /var/log/redmine_reminder.log 2>&1
```

> Replace `/path/to/redmine` with your actual installation path, e.g. `/var/www/redmine` or `/opt/redmine`.

**If you use rbenv or rvm**, specify the full executable path:

```cron
# With rbenv
0 8 * * * cd /path/to/redmine && /home/redmine/.rbenv/shims/bundle exec rake redmine:issue_reminder:send RAILS_ENV=production >> /var/log/redmine_reminder.log 2>&1

# With rvm
0 8 * * * cd /path/to/redmine && /usr/local/rvm/bin/rvm default do bundle exec rake redmine:issue_reminder:send RAILS_ENV=production >> /var/log/redmine_reminder.log 2>&1
```

**Preview without sending:** `DRY_RUN=1` lists who would receive which issues (it ignores the schedule and the on/off switch):

```bash
bundle exec rake redmine:issue_reminder:send RAILS_ENV=production DRY_RUN=1
```

**Audit log:** every reminder email (automatic, manual, admin panel, summary) is written
to `log/issue_reminder_audit.log` in the Redmine directory, one line per email, plus a
line at the start and end of each automatic run. This is a separate file from the cron
output above. Dry runs are not logged.

```text
2026-01-12 07:00:01 +0000 | run       | started  | Support: days=7 trackers=Bug, Feature statuses=all excluded=- ; Website: days=14 trackers=all statuses=all excluded=On hold
2026-01-12 07:00:04 +0000 | automatic | sent     | to=Jane Doe <jane@example.com> | by=- | issues=#12,#15
2026-01-12 07:00:05 +0000 | summary   | sent     | to=Team Lead <lead@example.com> | by=- | issues=7
2026-01-12 07:00:05 +0000 | run       | finished | reminder emails sent=3 failed=0 issues=7
2026-01-13 10:12:40 +0000 | manual    | sent     | to=Jane Doe <jane@example.com> | by=John Smith | issues=#12
```

The web server and the user running the rake task must both be able to write the file.
It contains names and email addresses: rotate and keep it according to your privacy
rules. With logrotate, use `copytruncate` (the web server keeps the file open).

**Check the log:**

```bash
tail -f /var/log/redmine_reminder.log
```

---

## Upgrading from 1.2.x

Run the plugin migration after updating the files:

```bash
bundle exec rake redmine:plugins:migrate NAME=redmine_issue_reminder RAILS_ENV=production
```

It enables the new project module *Issue reminders* in the projects that were selected
in the old settings, or in all active projects if none were selected (the old "empty =
all" behaviour) — unless the module is already enabled in some project. It then removes
the old setting. Nothing else changes in the database. If the plugin settings were never
saved, the migration cannot tell the installation apart from a new one: enable the module
in the projects that should get reminders by hand. Conversely, settings that were written
without the settings form (e.g. by a script) and no project with the module yet are
treated like 1.2.x settings. Requires Redmine 5.0 or later.

What behaves differently in 1.3.0:

- **Projects** take part through the project module *Issue reminders* (Project → Settings
  → Modules). The per-issue button, the admin panel and automatic reminders only cover
  projects with the module. If automatic reminders are on but no project has the module,
  the settings page shows a warning and each run writes a `skipped` line to the audit log.
- **Per-issue button:** only shown for open issues with an active assignee that match the
  project's trackers / statuses; closed issues can no longer be reminded. Users whose role
  has the new *Send issue reminders* permission can use it in addition to admins, the
  author and the assignee.
- **Emails:** new subjects ("[Reminder] 3 of your issue(s) without activity for 7+ days",
  "[Reminder] Jane Doe asks you to look at 1 issue(s)"), so adjust mail filters if you have
  any. The table shows the tracker instead of the project, and the last activity (any
  change) instead of the last comment. Times are shown in the recipient's time zone.
- **Admin panel** bulk sending only sends for eligible issues (as above).
- **New:** rules per project, summary email (permission *Receive issue reminder summary*),
  audit log, `DRY_RUN=1`, German translation.

---

## Running the tests

The plugin ships with unit and functional tests (Redmine's test framework, fixtures
included). From the Redmine root, with a `test` database configured:

```bash
RAILS_ENV=test bundle exec rake redmine:plugins:test NAME=redmine_issue_reminder
```

GitHub Actions runs them against Redmine 6.1 and 5.1 (`.github/workflows/test.yml`).

---

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a branch: `git checkout -b feature/my-improvement`
3. Commit your changes: `git commit -m 'feat: clear description'`
4. Open a Pull Request describing the problem it solves

For bugs, open an [issue](https://github.com/flitz-svg/redmine_issue_reminder/issues) with:
- Redmine and Ruby versions (`bundle exec ruby -v`)
- Operating system and version
- Exact steps to reproduce the error
- Full error message

---

## License

MIT License

Copyright (c) 2026 Maurizio Fiamene

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

---

<p align="center">
  Made with ❤️ for the Redmine community · <a href="https://github.com/flitz-svg/redmine_issue_reminder/issues">Report a bug</a> · <a href="https://github.com/flitz-svg/redmine_issue_reminder/issues">Request a feature</a>
</p>
