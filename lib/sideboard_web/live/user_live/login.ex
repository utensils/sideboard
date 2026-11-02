defmodule SideboardWeb.UserLive.Login do
  use SideboardWeb, :live_view

  alias Sideboard.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.auth flash={@flash} current_scope={@current_scope}>
      <div class="space-y-2">
        <h1 class="font-display text-4xl font-bold tracking-tight">
          {if @current_scope, do: "Confirm it's you", else: "Welcome back"}
        </h1>
        <p class="text-base-content/65">
          <%= if @current_scope do %>
            You need to reauthenticate to perform sensitive actions on your account.
          <% else %>
            Log in to see what your team and agents have been making.
          <% end %>
        </p>
      </div>

      <Layouts.social_logins />
      <div class="divider text-xs text-base-content/60 my-0">or with email</div>

      <div :if={local_mail_adapter?()} class="rounded-xl bg-info/10 p-3 text-sm flex gap-2">
        <.icon name="hero-information-circle" class="size-5 shrink-0 text-info" />
        <p>
          Local mail adapter: sent emails are in <.link href="/dev/mailbox" class="link">the mailbox page</.link>.
        </p>
      </div>

      <.form
        :let={f}
        for={@form}
        id="login_form_magic"
        action={~p"/users/log-in"}
        phx-submit="submit_magic"
        class="space-y-1"
      >
        <.input
          readonly={!!@current_scope}
          field={f[:email]}
          type="email"
          label="Email"
          placeholder="you@company.com"
          autocomplete="username"
          spellcheck="false"
          required
          phx-mounted={JS.focus()}
        />
        <.button variant="primary" class="btn btn-primary w-full">
          Log in with email
        </.button>
        <p class="text-xs text-base-content/60 text-center pt-1">We'll email you a sign-in link.</p>
      </.form>

      <details class="group rounded-xl border border-base-300 open:bg-base-100">
        <summary class="cursor-pointer list-none px-4 py-3 text-sm font-semibold flex items-center justify-between">
          Use a password instead
          <.icon name="hero-chevron-down-micro" class="size-4 transition group-open:rotate-180" />
        </summary>
        <.form
          :let={f}
          for={@form}
          id="login_form_password"
          action={~p"/users/log-in"}
          phx-submit="submit_password"
          phx-trigger-action={@trigger_submit}
          class="px-4 pb-4"
        >
          <.input
            readonly={!!@current_scope}
            field={f[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
          />
          <.input
            field={@form[:password]}
            type="password"
            label="Password"
            autocomplete="current-password"
            spellcheck="false"
          />
          <.button class="btn btn-primary w-full" name={@form[:remember_me].name} value="true">
            Log in and stay logged in
          </.button>
          <.button class="btn btn-ghost w-full mt-2">
            Log in only this time
          </.button>
        </.form>
      </details>

      <p :if={!@current_scope} class="text-sm text-center text-base-content/65">
        New to Sideboard?
        <.link navigate={~p"/users/register"} class="link link-primary font-semibold">Sign up</.link>
      </p>
    </Layouts.auth>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    email =
      Phoenix.Flash.get(socket.assigns.flash, :email) ||
        get_in(socket.assigns, [:current_scope, Access.key(:user), Access.key(:email)])

    form = to_form(%{"email" => email}, as: "user")

    {:ok, assign(socket, form: form, trigger_submit: false)}
  end

  @impl true
  def handle_event("submit_password", _params, socket) do
    {:noreply, assign(socket, :trigger_submit, true)}
  end

  def handle_event("submit_magic", %{"user" => %{"email" => email}}, socket) do
    if user = Accounts.get_user_by_email(email) do
      Accounts.deliver_login_instructions(
        user,
        &url(~p"/users/log-in/#{&1}")
      )
    end

    info =
      "If your email is in our system, you will receive instructions for logging in shortly."

    {:noreply,
     socket
     |> put_flash(:info, info)
     |> push_navigate(to: ~p"/users/log-in")}
  end

  defp local_mail_adapter? do
    Application.get_env(:sideboard, Sideboard.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
