class SearchController < ApplicationController
  def autocomplete
    term = params[:term].to_s
    return render json: [] if term.length < 3

    locations = Location
      .autocomplete_by_name(term)
      .map do |l|
        {
          label: "#{l.name} (#{[ l.city, l.state, helpers.foreign_country_name(l.country) ].compact_blank.join(', ')})",
          name: l.name,
          id: l.id,
          type: "location"
        }
      end

    cities = Location
      .matching_words(:city, term)
      .select("DISTINCT ON (city, state, country) city, state, country")
      .order("city, state, country")
      .map { |l| { label: [ l.city, l.state, helpers.foreign_country_name(l.country) ].compact_blank.join(", "), city: l.city, state: l.state, country: l.country, type: "city" } }

    render json: locations + cities
  end
end
