class MachineSummary
  TYPE_LABELS = { "em" => "Electro-mechanical", "me" => "Mechanical", "ss" => "Solid state" }.freeze
  DISPLAY_LABELS = {
    "alphanumeric" => "Alphanumeric display", "cga" => "CGA display", "dmd" => "Dot matrix display",
    "lcd" => "LCD display", "lights" => "Backglass lights", "reels" => "Score reels"
  }.freeze

  def self.group_name(machine)
    machine.machine_group&.name || machine.name
  end

  def self.version_label(machine, group_name)
    machine.name.start_with?(group_name) ? machine.name.delete_prefix(group_name).strip.delete_prefix("(").delete_suffix(")") : machine.name
  end

  attr_reader :machine_ids

  def initialize(machine, version_only: false)
    @machine = machine
    @version_only = version_only.present?
    @group = machine.all_machines_in_machine_group.sort_by(&:id)
    @machine_ids = (@version_only ? [ machine ] : @group).map(&:id)
  end

  def to_h
    @to_h ||= begin
      group_name = self.class.group_name(@machine)
      machines = @version_only ? [ @machine ] : @group
      oldest = machines.min_by { |m| m.year || Float::INFINITY }

      {
        name: @version_only ? @machine.name : group_name,
        group_name: group_name,
        version_only: @version_only,
        machine_id: @machine.id,
        canonical_id: @group.first.id,
        image_machine: ([ @machine ] + @group).find { |m| m.opdb_img.present? },
        opdb_id: ([ @machine ] + @group).find { |m| m.opdb_id.present? }&.opdb_id,
        details: [ oldest.manufacturer, oldest.year, TYPE_LABELS[oldest.machine_type], DISPLAY_LABELS[oldest.machine_display] ].compact_blank,
        versions: @group.size > 1 ? @group.map { |m| [ self.class.version_label(m, group_name).presence || m.name, m.id ] } : []
      }.merge(Rails.cache.fetch([ "machine_summary", @machine_ids ], expires_in: 1.hour) { stats })
    end
  end

  def as_json(*)
    s = to_h
    img = s[:image_machine]

    {
      machine_id: s[:machine_id],
      canonical_id: s[:canonical_id],
      name: s[:name],
      group_name: s[:group_name],
      version_only: s[:version_only],
      machine_ids: @machine_ids,
      image: img && { url: img.opdb_img, width: img.opdb_img_width, height: img.opdb_img_height },
      opdb_id: s[:opdb_id],
      details: s[:details],
      versions: s[:versions].map { |label, id| { label: label, machine_id: id } },
      rank: s[:rank],
      top_cities: s[:top_cities].map do |city, state, country, count, *corners|
        bounds = corners.compact.size == 4 ? %i[sw_lat sw_lon ne_lat ne_lon].zip(corners.map { |c| c.to_f.round(6) }).to_h : nil
        { city: city, state: state.presence, country: country, location_count: count, bounds: bounds }
      end,
      last_added: s[:last_added],
      life_list_count: s[:life_list_count],
      score_count: s[:score_count]
    }
  end

  private

  def stats
    lmxs = LocationMachineXref.where(machine_id: @machine_ids)
    last_lmx = lmxs.where.not(created_at: nil).order(created_at: :desc).includes(:location).first
    location = last_lmx&.location

    {
      rank: rank(@group.sum(&:lmx_count)),
      top_cities: lmxs.joins(:location)
        .group("locations.city", "locations.state", "locations.country")
        .having("COUNT(DISTINCT locations.id) > 1")
        .order(Arel.sql("COUNT(DISTINCT locations.id) DESC, locations.city"))
        .limit(5)
        .pluck("locations.city", "locations.state", "locations.country", Arel.sql("COUNT(DISTINCT locations.id)"),
               Arel.sql("MIN(locations.lat)"), Arel.sql("MIN(locations.lon)"), Arel.sql("MAX(locations.lat)"), Arel.sql("MAX(locations.lon)")),
      last_added: location && { location_id: location.id, name: location.name, city: location.city, state: location.state.presence, country: location.country, created_at: last_lmx.created_at },
      life_list_count: UserMachineXref.where(machine_id: @machine_ids).distinct.count(:user_id),
      score_count: MachineScoreXref.where(machine_id: @machine_ids).count
    }
  end

  # Versions in a machine group share one rank
  def rank(lmx_count)
    return nil unless lmx_count.positive?

    sql = <<~SQL
      SELECT COUNT(*) + 1 FROM (
        SELECT SUM(lmx_count) AS total FROM machines
        GROUP BY COALESCE('g' || machine_group_id, 'm' || id)
      ) totals WHERE total > ?
    SQL
    Machine.connection.select_value(Machine.sanitize_sql_array([ sql, lmx_count ]))
  end
end
