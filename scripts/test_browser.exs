alias Ecto.Adapters.SQL.Sandbox
alias Sideboard.{Library, LibraryFixtures, OrgsFixtures, Repo}
alias SideboardWeb.Endpoint

unless Mix.env() == :test, do: raise("Run browser tests with MIX_ENV=test")

Logger.configure(level: :warning)
Mix.Task.run("assets.build")
Mix.Task.run("ecto.create", ["--quiet"])
Mix.Task.run("ecto.migrate", ["--quiet"])

port = System.get_env("SIDEBOARD_BROWSER_PORT", "4747") |> String.to_integer()

Application.put_env(
  :sideboard,
  Endpoint,
  Keyword.merge(Application.fetch_env!(:sideboard, Endpoint),
    server: true,
    http: [ip: {127, 0, 0, 1}, port: port],
    url: [host: "localhost", port: port]
  )
)

{:ok, _apps} = Application.ensure_all_started(:sideboard)
Sandbox.mode(Repo, :manual)
owner = Sandbox.start_owner!(Repo, shared: true)

try do
  scope = OrgsFixtures.org_scope_fixture()
  artifact = LibraryFixtures.artifact_fixture(scope, html: "<p>Milestone</p>")
  {:ok, shared} = Library.share_artifact(scope, artifact.id)

  tests = Path.wildcard(Path.expand("../test/browser/*.test.mjs", __DIR__))

  {_, status} =
    System.cmd("node", ["--test" | tests],
      env: [{"SHARED_URL", Endpoint.url() <> "/s/" <> shared.share_token}],
      into: IO.stream(),
      stderr_to_stdout: true
    )

  if status != 0, do: raise("Chrome regression tests failed")
after
  Sandbox.stop_owner(owner)
end
