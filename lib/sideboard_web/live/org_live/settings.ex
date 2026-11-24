defmodule SideboardWeb.OrgLive.Settings do
  use SideboardWeb, :live_view

  alias Sideboard.Orgs
  alias Sideboard.Orgs.Membership

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      user_orgs={@user_orgs}
      active={:settings}
    >
      <.header>
        Workspace settings
        <:subtitle>{@current_scope.org.name}</:subtitle>
      </.header>

      <Layouts.settings_tabs org_slug={@current_scope.org.slug} current={@live_action} />

      <section :if={@live_action == :general}>
        <.form
          for={@org_form}
          id="org-settings-form"
          phx-change="validate_org"
          phx-submit="save_org"
          class="sb-card p-6 space-y-1"
        >
          <.input field={@org_form[:name]} label="Name" required />
          <.input field={@org_form[:slug]} label="URL" required />
          <div class="flex justify-end pt-2">
            <.button class="btn btn-primary" phx-disable-with="Saving...">Save changes</.button>
          </div>
        </.form>
      </section>

      <section :if={@live_action == :members} class="space-y-8">
        <div class="sb-card overflow-x-auto">
          <table class="table" id="members">
            <thead>
              <tr>
                <th>Member</th>
                <th>Role</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={m <- @members} id={"member-#{m.id}"}>
                <td class="max-w-72">
                  <div class="flex items-center gap-3 min-w-0">
                    <.avatar name={Sideboard.Orgs.display_name(m.user)} src={m.user.avatar_url} />
                    <div class="min-w-0">
                      <p class="font-semibold truncate">{Sideboard.Orgs.display_name(m.user)}</p>
                      <p class="text-xs text-base-content/60 truncate">{m.user.email}</p>
                    </div>
                  </div>
                </td>
                <td>
                  <form phx-change="change_role" id={"role-form-#{m.id}"}>
                    <input type="hidden" name="membership_id" value={m.id} />
                    <select
                      name="role"
                      class="select select-sm"
                      disabled={m.user_id == @current_scope.user.id}
                    >
                      <option :for={r <- Membership.roles()} value={r} selected={r == m.role}>
                        {r}
                      </option>
                    </select>
                  </form>
                </td>
                <td class="text-right">
                  <button
                    :if={m.user_id != @current_scope.user.id}
                    phx-click="remove_member"
                    phx-value-id={m.id}
                    data-confirm="Remove this member?"
                    class="btn btn-ghost btn-sm"
                  >
                    Remove
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <div class="sb-card p-6">
          <h2 class="font-display text-lg font-semibold mb-3">Invite someone</h2>
          <.form
            for={@invite_form}
            id="invite-form"
            phx-submit="invite"
            class="flex flex-wrap gap-2 items-end"
          >
            <div class="flex-1 min-w-48">
              <.input field={@invite_form[:email]} type="email" label="Email" required />
            </div>
            <.input
              field={@invite_form[:role]}
              type="select"
              label="Role"
              options={[:viewer, :editor, :admin]}
            />
            <.button class="btn btn-primary mb-2" phx-disable-with="Sending...">Send invite</.button>
          </.form>
        </div>

        <div :if={@invitations != []} class="sb-card p-6">
          <h2 class="font-display text-lg font-semibold mb-2">Pending invitations</h2>
          <ul class="divide-y divide-base-300" id="invitations">
            <li
              :for={i <- @invitations}
              id={"invitation-#{i.id}"}
              class="flex items-center gap-2 py-2"
            >
              <span class="flex-1 truncate">{i.email}</span>
              <span class="rounded-full bg-base-200 px-2 py-0.5 text-xs font-semibold">{i.role}</span>
              <span :if={i.delivery_status == :failed} class="text-sm text-error">Delivery failed</span>
              <span :if={i.delivery_status == :pending} class="text-sm">Awaiting delivery</span>
              <button
                id={"resend-invitation-#{i.id}"}
                phx-click="resend_invitation"
                phx-value-id={i.id}
                phx-disable-with="Sending…"
                class="btn btn-ghost btn-sm"
              >
                Resend
              </button>
              <button phx-click="revoke_invitation" phx-value-id={i.id} class="btn btn-ghost btn-sm">
                Revoke
              </button>
            </li>
          </ul>
        </div>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Workspace settings")}
  end

  @impl true
  def handle_params(_params, _url, socket) do
    {:noreply, load(socket, socket.assigns.live_action)}
  end

  defp load(socket, :general) do
    assign(socket, org_form: to_form(Orgs.change_org(socket.assigns.current_scope.org)))
  end

  defp load(socket, :members) do
    scope = socket.assigns.current_scope

    socket
    |> assign(members: Orgs.list_members(scope))
    |> assign(invitations: Orgs.list_pending_invitations(scope))
    |> assign(invite_form: to_form(Orgs.change_invitation(%{role: :editor})))
  end

  @impl true
  def handle_event("validate_org", %{"organization" => params}, socket) do
    changeset =
      socket.assigns.current_scope.org
      |> Orgs.change_org(params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, org_form: to_form(changeset))}
  end

  def handle_event("save_org", %{"organization" => params}, socket) do
    case Orgs.update_org(socket.assigns.current_scope, params) do
      {:ok, org} ->
        {:noreply,
         socket
         |> put_flash(:info, "Workspace updated.")
         |> push_navigate(to: ~p"/o/#{org.slug}/settings")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, org_form: to_form(changeset))}
    end
  end

  def handle_event("change_role", %{"membership_id" => id, "role" => role}, socket) do
    socket.assigns.current_scope
    |> Orgs.update_member_role(id, role)
    |> member_result(socket, "Role updated.")
  end

  def handle_event("remove_member", %{"id" => id}, socket) do
    socket.assigns.current_scope
    |> Orgs.remove_member(id)
    |> member_result(socket, "Member removed.")
  end

  def handle_event("invite", %{"invitation" => params}, socket) do
    result = Orgs.invite(socket.assigns.current_scope, params, &url(~p"/invitations/#{&1}"))
    invitation_result(socket, result)
  end

  def handle_event("resend_invitation", %{"id" => id}, socket) do
    result =
      Orgs.resend_invitation(socket.assigns.current_scope, id, &url(~p"/invitations/#{&1}"))

    invitation_result(socket, result)
  end

  def handle_event("revoke_invitation", %{"id" => id}, socket) do
    socket.assigns.current_scope
    |> Orgs.revoke_invitation(id)
    |> member_result(socket, "Invitation revoked.")
  end

  defp invitation_result(socket, result) do
    case result do
      {:ok, invitation} ->
        {:noreply,
         socket
         |> put_flash(:info, "Invitation sent to #{invitation.email}.")
         |> load(:members)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, invite_form: to_form(changeset, action: :insert))}

      {:error, :delivery_failed} ->
        {:noreply,
         socket
         |> put_flash(
           :error,
           "Email delivery failed. Check the mail configuration and resend the pending invitation."
         )
         |> load(:members)}

      {:error, _reason} ->
        {:noreply,
         socket |> put_flash(:error, "This invitation is unavailable.") |> load(:members)}
    end
  end

  defp member_result({:ok, _}, socket, message) do
    {:noreply, socket |> put_flash(:info, message) |> load(:members)}
  end

  defp member_result({:error, :last_owner}, socket, _message) do
    {:noreply,
     socket |> put_flash(:error, "A workspace needs at least one owner.") |> load(:members)}
  end

  defp member_result({:error, :forbidden}, socket, _message) do
    {:noreply, socket |> put_flash(:error, "Only owners can change owners.") |> load(:members)}
  end

  defp member_result({:error, _}, socket, _message) do
    {:noreply, socket |> put_flash(:error, "Something went wrong.") |> load(:members)}
  end
end
