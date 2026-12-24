# Support Incident Tracker for n8n

**[Download the free ZIP](https://github.com/aomizuki0307/n8n-support-incident-tracker/releases/latest/download/Support-Incident-Tracker-Free.zip)** · [Setup guide](Guide.md) · [Watch the walkthrough](https://www.youtube.com/watch?v=1DJJ6XdLHJI)

When three different customers report the same checkout error in 15 minutes, this free n8n workflow flags a possible incident in Discord. Retrying a request with the same event ID doesn't create another ticket or inflate the customer count.

## Try the free workflow

**For a private test**, extract the ZIP and open `index.html` in your browser. The checklist keeps your place as you open the guide and return in the same tab. You’ll need self-hosted n8n, an empty PostgreSQL database, a separate database login for n8n and a webhook for a private Discord channel. We tested n8n 2.50.9, 3.0.0 and 3.7.5 with PostgreSQL 16. We haven’t tested n8n Cloud or hosted Supabase.

**Already using Free?** If you have v1.0.2, keep your workflow and database. Only the guides and checklist changed in v1.0.3. If you have v1.0.0 or v1.0.1, [follow the update steps](Guide.md#update-the-same-edition) for the n8n 3.0.0 setup fix.

Follow the [setup guide](Guide.md#install), then send the [five sample requests](example-events.json) with Node.js 22 or newer, or use curl. One is a retry, so you should see four tickets and one incident.

**For live reports**, your backend must send authenticated POST requests to the n8n webhook with stable event and customer IDs. The workflow doesn’t monitor your inbox. You can run the sample test before connecting your app.

Free includes reminders for unacknowledged tickets and a daily summary. You can run it without AI or a GitHub account. [Free edition license](License.txt)

## Support Incident Tracker Pro

If your team tracks fixes in GitHub, Pro opens one issue per new incident and posts updated customer counts on that issue. When engineering closes it, an hourly check queues a Discord reminder for support to follow up. Your team decides when to resolve each ticket.

[Watch the Pro demo on YouTube (1:28)](https://www.youtube.com/watch?v=qTDdUu3SEvU)

Pro includes the full workflow and a guide to upgrading from Free. A one-time payment of US$15 covers internal use by one organization.

**[Get Support Incident Tracker Pro on Gumroad](https://yamaguchi346.gumroad.com/l/support-incident-tracker-pro)** · 14-day money-back guarantee
