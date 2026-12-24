# HTML UI

Layout and styling are up to the implementation. Browser tests find things by accessible
role and name, so these names are fixed. That also keeps the pages usable with a screen
reader.

| Page | Path | Must have |
|---|---|---|
| Sign up | `/sign-up` | Fields **Name**, **Email**, **Password**, **Time zone**; button **Create account** |
| Sign in | `/sign-in` | Fields **Email**, **Password**; button **Sign in** |
| Lists | `/` | Heading **Lists**; field **List name**; button **Create list**; a link per list; if there are recommendations, heading **Today** and a link to each |
| List | linked from Lists | Heading with its name; field **New to-do**; button **Add to-do**; a list item per todo |
| Todo | linked from its title | Fields **Title**, **Description**, **Status**, **Priority**, **Assignee**, **Due date**, **Due time**, **Due time zone**, **Repeats**; button **Save** |
| Members | link **Members** in a list | A list item per member; for the owner, fields **Email** and **Role**, button **Send invitation**, and buttons **Remove …** and **Change role of …** |
| Activity | link **Activity** in a list | A list item per entry, naming who did it |
| Invitation | from the email | Button **Accept invitation** |
| Trash | link **Trash** | A **Restore …** button per item |
| Settings | link **Settings** | Fields **Name**, **Time zone**; button **Save**; field **Token name**; button **Create token**; field **App name**; button **Create app password** |

- Every signed-in page has links to Lists, Trash and Settings, and a **Sign out** button.
- Each todo in a list has buttons named **Complete …** (or **Reopen …** if finished) and
  **Delete …**, with its title in place of the dots.
- After a deletion, a message with role `status` offers an **Undo** button.
- Problems are shown in an element with role `alert`. This includes a stale edit, which
  must not overwrite the newer version or lose what the user typed.
- Viewers see lists and todos without the controls for changing them.
- An open list shows other people's changes within 3 seconds, without losing text being
  typed into **New to-do**.
- Signed-out visitors are sent to sign in, then back to where they were going.
- A new token's or app password's secret is shown once, in a field.
- Pages work without JavaScript, apart from live updates.
