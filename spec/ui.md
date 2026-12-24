# HTML UI

Layout and styling are up to the implementation. Browser tests find things by accessible
role and name, so these names are fixed. That also keeps the pages usable with a screen
reader.

| Page | Path | Must have |
|---|---|---|
| Sign up | `/sign-up` | Fields **Name**, **Email**, **Password**, **Time zone**; button **Create account** |
| Sign in | `/sign-in` | Fields **Email**, **Password**; button **Sign in**; button **Sign in with a passkey**; link **Continue with …**, naming the provider |
| Lists | `/` | Heading **Lists**; field **List name**; button **Create list**; a link per list; if there are recommendations, heading **Today** and a link to each |
| List | linked from Lists | Heading with its name; field **New to-do**; button **Add to-do**; a list item per todo |
| Quick add | from a list, if the user has turned AI on | On the list, field **Describe a to-do** and button **Draft**. They lead to a form with the fields of Todo and a button **Add to-do** |
| Todo | linked from its title | Fields **Title**, **Description**, **Status**, **Priority**, **Assignee**, **Due date**, **Due time**, **Due time zone**, **Repeats**, **Estimate in minutes**; button **Save**; field **File**; button **Attach**; per attachment, a link to download it and a button **Delete …** |
| Search | link **Search** | Field **Words to find**; button **Search**; a link per todo found |
| Members | link **Members** in a list | A list item per member; for the owner, fields **Email** and **Role**, button **Send invitation**, and buttons **Remove …** and **Change role of …** |
| Activity | link **Activity** in a list | A list item per entry, naming who did it |
| Invitation | from the email | Button **Accept invitation** |
| Trash | link **Trash** | A **Restore …** button per item |
| Settings | link **Settings** | Fields **Name**, **Time zone**; button **Save**; field **Token name**; button **Create token**; field **App name**; button **Create app password**; field **Passkey name**; button **Add passkey**; a button **Remove …** per passkey; link **Link …**, naming the provider |
| Link account | after signing in with a provider | Button **Link account** |

- Every signed-in page has links to Lists, Search, Trash and Settings, and a **Sign out** button.
- Each todo in a list has buttons named **Complete …** (or **Reopen …** if finished) and
  **Delete …**, with its title in place of the dots.
- After a deletion, a message with role `status` offers an **Undo** button.
- Problems are shown in an element with role `alert`. This includes a stale edit, which
  must not overwrite the newer version or lose what the user typed.
- Viewers see lists and todos without the controls for changing them.
- An open list shows other people's changes within 3 seconds, without losing text being
  typed into **New to-do**.
- With [AI](ai.md) configured, Settings has a checkbox **Use AI features**. For users who turn it
  on, **Today** has a button **Brief me**, which fills a list named **Briefing**.
- Signed-out visitors are sent to sign in, then back to where they were going.
- A new token's or app password's secret is shown once, in a field.
- Pages work without JavaScript, apart from live updates, passkeys and the briefing.
