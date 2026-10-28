# Sample data for local development:
#
#     mix run priv/repo/seeds.exs
#
# Creates dev@example.com (password "sideboard-dev") with a few artifacts in
# their personal workspace. Running it again adds nothing.

alias Sideboard.{Accounts, Library, Orgs, Repo}
alias Sideboard.Accounts.{Scope, User}

email = "dev@example.com"

user =
  Repo.get_by(User, email: email) ||
    (
      {:ok, user} = Accounts.register_user(%{email: email, name: "Dev"})
      user = user |> User.confirm_changeset() |> Repo.update!()
      {:ok, {user, _}} = Accounts.update_user_password(user, %{password: "sideboard-dev"})
      user
    )

{org, role} = Orgs.default_user_org(user)
scope = user |> Scope.for_user() |> Scope.put_org(org, role)

if Library.list_artifacts(scope) == [] do
  {:ok, reports} = Library.create_folder(scope, %{name: "Reports"})

  {:ok, _} =
    Library.create_artifact(scope, %{
      title: "Weekly signups",
      description: "Signups per day, drawn with Chart.js from jsDelivr.",
      folder_id: reports.id,
      tags: ["metrics", "growth"],
      source: :mcp,
      change_summary: "First draft",
      html: """
      <!doctype html>
      <html>
        <head>
          <meta charset="utf-8">
          <title>Weekly signups</title>
          <script src="https://cdn.jsdelivr.net/npm/chart.js@4.4.4/dist/chart.umd.min.js"></script>
          <style>body { font-family: system-ui, sans-serif; margin: 2rem; color: #1f2937; }</style>
        </head>
        <body>
          <h1>Weekly signups</h1>
          <canvas id="chart" height="120"></canvas>
          <script>
            new Chart(document.getElementById("chart"), {
              type: "bar",
              data: {
                labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
                datasets: [{ label: "Signups", data: [42, 51, 38, 64, 71, 29, 33], backgroundColor: "#6366f1" }]
              }
            });
          </script>
        </body>
      </html>
      """
    })

  {:ok, _} =
    Library.create_artifact(scope, %{
      title: "Launch checklist",
      description: "An interactive checklist; state lives only in the page.",
      tags: ["planning"],
      source: :mcp,
      html: """
      <!doctype html>
      <html>
        <head>
          <meta charset="utf-8">
          <title>Launch checklist</title>
          <style>
            body { font-family: system-ui, sans-serif; margin: 2rem; max-width: 40rem; }
            li { padding: .25rem 0; } .done { text-decoration: line-through; color: #9ca3af; }
          </style>
        </head>
        <body>
          <h1>Launch checklist</h1>
          <p id="progress"></p>
          <ul id="items"></ul>
          <script>
            const items = ["Write announcement", "Update docs", "Record demo", "Tell support", "Ship it"];
            const done = new Set();
            const list = document.getElementById("items");
            function render() {
              list.innerHTML = "";
              items.forEach((text, i) => {
                const li = document.createElement("li");
                li.innerHTML = `<label><input type="checkbox" ${done.has(i) ? "checked" : ""}> ${text}</label>`;
                li.className = done.has(i) ? "done" : "";
                li.querySelector("input").onchange = () => { done.has(i) ? done.delete(i) : done.add(i); render(); };
                list.appendChild(li);
              });
              document.getElementById("progress").textContent = `${done.size} of ${items.length} done`;
            }
            render();
          </script>
        </body>
      </html>
      """
    })

  {:ok, _} =
    Library.create_artifact(scope, %{
      title: "Design principles",
      description: "A plain styled document.",
      tags: ["design"],
      source: :mcp,
      html: """
      <!doctype html>
      <html>
        <head>
          <meta charset="utf-8">
          <title>Design principles</title>
          <style>
            body { font-family: Georgia, serif; margin: 3rem auto; max-width: 36rem; line-height: 1.6; color: #111827; }
            h1 { font-family: system-ui, sans-serif; } blockquote { border-left: 4px solid #6366f1; margin: 0; padding-left: 1rem; color: #4b5563; }
          </style>
        </head>
        <body>
          <h1>Design principles</h1>
          <blockquote>Make the common case fast and the rare case possible.</blockquote>
          <h2>1. Content first</h2>
          <p>Every screen exists to show someone's work. Chrome stays out of the way.</p>
          <h2>2. Nothing is lost</h2>
          <p>Every change is a version. Conflicts are surfaced, never silently resolved.</p>
          <p><a href="https://example.com">Links open in a new tab.</a></p>
        </body>
      </html>
      """
    })

  IO.puts("Seeded #{email} / sideboard-dev with 3 artifacts in #{org.name}")
else
  IO.puts("#{email} already has artifacts; nothing to seed")
end
