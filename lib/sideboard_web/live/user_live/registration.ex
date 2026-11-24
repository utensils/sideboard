defmodule SideboardWeb.UserLive.Registration do
  use SideboardWeb, :live_view

  alias Sideboard.Accounts
  alias Sideboard.Accounts.User

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.auth flash={@flash} current_scope={@current_scope}>
      <div class="space-y-2">
        <p class="text-sm font-semibold text-primary">Register</p>
        <h1 class="font-display text-4xl font-bold tracking-tight">Create your account</h1>
        <p class="text-base-content/65">
          You'll get a personal workspace right away. Invite your team whenever you're ready.
        </p>
      </div>

      <Layouts.social_logins />
      <div class="divider text-xs text-base-content/60 my-0">or with email</div>

      <.form for={@form} id="registration_form" phx-submit="save" phx-change="validate">
        <.input
          field={@form[:email]}
          type="email"
          label="Email"
          placeholder="you@company.com"
          autocomplete="username"
          spellcheck="false"
          required
          phx-mounted={JS.focus()}
        />

        <.button phx-disable-with="Creating account..." class="btn btn-primary w-full">
          Create an account
        </.button>
      </.form>

      <p class="text-sm text-center text-base-content/65">
        Already have an account?
        <.link navigate={~p"/users/log-in"} class="link link-primary font-semibold">Log in</.link>
      </p>
    </Layouts.auth>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: SideboardWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    changeset = Accounts.change_user_email(%User{}, %{}, validate_unique: false)

    {:ok, assign_form(socket, changeset), temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        result = Accounts.deliver_login_instructions(user, &url(~p"/users/log-in/#{&1}"))

        socket =
          case result do
            {:ok, _} ->
              put_flash(
                socket,
                :info,
                "An email was sent to #{user.email}, please access it to confirm your account."
              )

            {:error, _} ->
              put_flash(
                socket,
                :error,
                "Your account was created, but we couldn't send the confirmation email. Ask your administrator to check email delivery, then use Log in with email to request a new link."
              )
          end

        {:noreply,
         socket |> put_flash(:email, user.email) |> push_navigate(to: ~p"/users/log-in")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = Accounts.change_user_email(%User{}, user_params, validate_unique: false)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end
