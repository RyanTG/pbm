require 'spec_helper'

describe Api::V1::MachinesController, type: :request do
  describe '#index' do
    before(:each) do
      FactoryBot.create(:machine, id: 66, name: 'Cleo', manufacturer: 'Stern', machine_group_id: 1)
      FactoryBot.create(:machine, id: 67, name: 'Bawb', manufacturer: 'Williams', machine_group_id: 2)
    end

    it 'returns all machines in the database' do
      get '/api/v1/machines.json'

      expect(response.body).to include('Cleo')
      expect(response.body).to include('Bawb')
    end

    it 'respects manufacturer param' do
      get '/api/v1/machines.json?manufacturer=Stern'

      expect(response.body).to include('Cleo')
      expect(response.body).to_not include('Bawb')
    end

    it 'respects machine_group+id param' do
      get '/api/v1/machines.json?machine_group_id=1'

      expect(response.body).to include('Cleo')
      expect(response.body).to_not include('Bawb')
    end

    it 'respects id param' do
      get '/api/v1/machines.json?id=66'

      expect(response.body).to include('Cleo')
      expect(response.body).to_not include('Bawb')
    end

    it 'respects no_details param' do
      get '/api/v1/machines.json?no_details=1'

      expect(response.body).to include('Cleo')
      expect(response.body).to include('Bawb')

      expect(response.body.scan('is_active').size).to eq(0)
      expect(response.body.scan('created_at').size).to eq(0)
      expect(response.body.scan('updated_at').size).to eq(0)
      expect(response.body.scan('ipdb_id').size).to eq(0)
      expect(response.body.scan('lmx_count').size).to eq(0)
    end

    it 'excludes lmx_count when no_details param is used without lmx_count param' do
      get '/api/v1/machines.json?no_details=1&manufacturer=Stern'

      expect(response.body.scan('lmx_count').size).to eq(0)
    end

    it 'includes lmx_count when no_details and lmx_count params are both present' do
      Machine.find(66).update_columns(lmx_count: 3)

      get '/api/v1/machines.json?no_details=1&lmx_count=1'

      expect(response.body.scan('lmx_count').size).to eq(2)
      expect(response.body).to include('"lmx_count":3')
    end

    it 'includes lmx_count by default when no_details is not set' do
      Machine.find(66).update_columns(lmx_count: 3)

      get '/api/v1/machines.json'

      expect(response.body).to include('"lmx_count":3')
    end

    it 'respects region filter' do
      portland = FactoryBot.create(:region)
      location = FactoryBot.create(:location, region: portland)
      FactoryBot.create(:location_machine_xref, location: location, machine: FactoryBot.create(:machine, id: 7, name: 'Cleo'))

      chicago = FactoryBot.create(:region)
      another_location = FactoryBot.create(:location, region: chicago)
      FactoryBot.create(:location_machine_xref, location: another_location, machine: FactoryBot.create(:machine, id: 77, name: 'Bawb'))

      get "/api/v1/machines.json?region_id=#{portland.id}"

      expect(response.body).to include('Cleo')
      expect(response.body).not_to include('Bawb')
    end
  end

  describe '#summary' do
    before(:each) do
      group = FactoryBot.create(:machine_group, name: 'Godzilla')
      @pro = FactoryBot.create(:machine, name: 'Godzilla (Pro)', manufacturer: 'Stern', year: 2021, machine_type: 'ss', machine_display: 'lcd', machine_group: group, opdb_id: 'GweeP-MW9Wd', opdb_img: 'https://img.opdb.org/godzilla.jpg', opdb_img_width: 640, opdb_img_height: 480, lmx_count: 3)
      @premium = FactoryBot.create(:machine, name: 'Godzilla (Premium)', manufacturer: 'Stern', year: 2021, machine_group: group, lmx_count: 1)
      FactoryBot.create(:machine, name: 'Jaws', machine_group: nil, lmx_count: 10)
      @rare = FactoryBot.create(:machine, name: 'Rare', machine_group: nil, lmx_count: 0)

      portland = [ [ 45.5207, -122.6628 ], [ 45.5591, -122.6455 ] ].each_with_index.map { |(lat, lon), i| FactoryBot.create(:location, name: "PDX #{i}", city: 'Portland', state: 'OR', lat: lat, lon: lon) }
      paris = Array.new(2) { |i| FactoryBot.create(:location, name: "Paris #{i}", city: 'Paris', state: nil, country: 'FR', lat: 48.8566, lon: 2.3522) }
      @lonely = FactoryBot.create(:location, name: 'Lonely', city: 'Salem', state: 'OR')
      (portland + paris).each { |l| FactoryBot.create(:location_machine_xref, location: l, machine: @pro) }
      FactoryBot.create(:location_machine_xref, location: @lonely, machine: @premium, created_at: 1.minute.from_now)

      FactoryBot.create(:user_machine_xref, machine: @pro)
      FactoryBot.create(:user_machine_xref, machine: @premium)
      FactoryBot.create(:machine_score_xref, machine_id: @pro.id, location_machine_xref: LocationMachineXref.first)
    end

    def summary
      JSON.parse(response.body)['machine_summary']
    end

    it 'summarizes the whole machine group' do
      get "/api/v1/machines/#{@premium.id}/summary.json"

      expect(summary).to include(
        'machine_id' => @premium.id,
        'canonical_id' => @pro.id,
        'name' => 'Godzilla',
        'group_name' => 'Godzilla',
        'version_only' => false,
        'machine_ids' => [ @pro.id, @premium.id ],
        'image' => { 'url' => 'https://img.opdb.org/godzilla.jpg', 'width' => 640, 'height' => 480 },
        'opdb_id' => 'GweeP-MW9Wd',
        'details' => [ 'Stern', 2021, 'Solid state', 'LCD display' ],
        'versions' => [ { 'label' => 'Pro', 'machine_id' => @pro.id }, { 'label' => 'Premium', 'machine_id' => @premium.id } ],
        'rank' => 2,
        'top_cities' => [
          { 'city' => 'Paris', 'state' => nil, 'country' => 'FR', 'location_count' => 2, 'bounds' => { 'sw_lat' => 48.8566, 'sw_lon' => 2.3522, 'ne_lat' => 48.8566, 'ne_lon' => 2.3522 } },
          { 'city' => 'Portland', 'state' => 'OR', 'country' => 'US', 'location_count' => 2, 'bounds' => { 'sw_lat' => 45.5207, 'sw_lon' => -122.6628, 'ne_lat' => 45.5591, 'ne_lon' => -122.6455 } }
        ],
        'life_list_count' => 2,
        'score_count' => 1
      )
      expect(summary['last_added']).to include('location_id' => @lonely.id, 'name' => 'Lonely', 'city' => 'Salem', 'state' => 'OR')
      expect(summary['last_added']['created_at']).to be_present
    end

    it 'scopes to one version with version_only' do
      get "/api/v1/machines/#{@premium.id}/summary.json", params: { version_only: 1 }

      expect(summary).to include(
        'name' => 'Godzilla (Premium)',
        'group_name' => 'Godzilla',
        'version_only' => true,
        'machine_ids' => [ @premium.id ],
        'details' => [ 'Stern', 2021 ],
        'image' => { 'url' => 'https://img.opdb.org/godzilla.jpg', 'width' => 640, 'height' => 480 },
        'rank' => 2,
        'top_cities' => [],
        'life_list_count' => 1,
        'score_count' => 0
      )
      expect(summary['last_added']['location_id']).to eq(@lonely.id)
    end

    it 'ignores version_only for ungrouped machines and handles missing data' do
      get "/api/v1/machines/#{@rare.id}/summary.json", params: { version_only: 1 }

      expect(summary).to include(
        'name' => 'Rare',
        'version_only' => false,
        'image' => nil,
        'versions' => [],
        'rank' => nil,
        'top_cities' => [],
        'last_added' => nil,
        'life_list_count' => 0,
        'score_count' => 0
      )
    end

    it 'returns an error for an unknown machine' do
      get '/api/v1/machines/-1/summary.json'

      expect(JSON.parse(response.body)['errors']).to eq('Failed to find machine')
    end
  end
end
