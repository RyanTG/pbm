module MachinePagesHelper
  # Returns [machine, version_only]; version_only is a single version of a grouped machine
  # Other filters only narrow the results, so they don't hide the summary
  def machine_summary_target(params)
    return nil if @region || params[:by_location_id].present?

    selected = %i[by_machine_id by_machine_single_id by_machine_id_ic by_machine_single_id_ic].flat_map { |k| Array(params[k]).compact_blank.map { |id| [ k, id ] } }
    return nil unless selected.size == 1

    key, id = selected.first
    machine = Machine.find_by(id:)
    return nil if machine.nil?

    # The map JS sends ungrouped machines as by_machine_single_id, which shows the same results
    [ machine, %i[by_machine_single_id by_machine_single_id_ic].include?(key) && machine.machine_group_id.present? ]
  end

  def machine_page_title(machine, version_only: false)
    "#{version_only ? machine.name : machine_page_name(machine)} - Where to Play - Pinball Map"
  end

  def machine_page_canonical_ids(machines)
    group_ids = machines.filter_map(&:machine_group_id).uniq
    group_min_ids = group_ids.empty? ? {} : Machine.where(machine_group_id: group_ids).group(:machine_group_id).minimum(:id)
    machines.to_h { |m| [ m.id, m.machine_group_id ? group_min_ids[m.machine_group_id] : m.id ] }
  end

  def machine_page_description(machine, version_only: false)
    group = machine.all_machines_in_machine_group.sort_by(&:id)
    machines = version_only ? [ machine ] : group
    group_name = machine_page_name(machine)
    oldest = machines.min_by { |m| m.year || Float::INFINITY }
    location_count = LocationMachineXref.where(machine_id: machines.map(&:id)).distinct.count(:location_id)

    desc = "Where to play #{version_only ? machine.name : group_name}#{oldest.year_and_manufacturer} pinball. "
    desc += location_count.zero? ? "It isn't currently listed at any locations on Pinball Map." : "Pinball Map lists it at #{number_with_delimiter(location_count)} #{'location'.pluralize(location_count)}."
    if group.size > 1
      versions = (version_only ? group - [ machine ] : group).map { |m| machine_version_label(m, group_name) }
      desc += " #{version_only ? 'Other versions' : 'Versions'}: #{versions.compact_blank.join(', ')}."
    end
    desc
  end

  def machine_summary(machine, version_only: false)
    summary = MachineSummary.new(machine, version_only: version_only)
    summary.to_h.merge(in_my_life_list: current_user && UserMachineXref.where(user: current_user, machine_id: summary.machine_ids).exists?)
  end

  private

  def machine_page_name(machine)
    MachineSummary.group_name(machine)
  end

  def machine_version_label(machine, group_name)
    MachineSummary.version_label(machine, group_name)
  end
end
