# Cambiar exclusivamente la ficha de China continental, sin afectar a otras tiendas.
def tiendas(ruta)
  filas = get(ruta, {"include"=>"territory","limit"=>200})
  datos = filas.to_h { |f| [f.dig("relationships","territory","data","id"), f] }
  abort("Territorios ambiguos") if datos.key?(nil) || datos.size != filas.size
  datos
end

def excluir_china(id)
  disponibilidad = get("apps/#{id}/appAvailabilityV2")
  paises = get("territories", {"limit"=>200}).map { |r| r.fetch("id") }.uniq
  abort("Catálogo inesperado") unless paises.include?("CHN") && paises.include?("ESP") && (150...200).cover?(paises.size)
  unless disponibilidad
    puts "Nueva configuración de #{paises.size} territorios"
    filas = paises.map do |pais|
      {type: "territoryAvailabilities", id: "${#{pais}}", attributes: {available: pais != "CHN"},
       relationships: {territory: {data: {type: "territories", id: pais}}}}
    end
    data = {type: "appAvailabilities", attributes: {availableInNewTerritories: false},
      relationships: {app: {data: {type: "apps", id: id}},
      territoryAvailabilities: {data: filas.map { |f| f.slice(:type,:id) }}}}
    disponibilidad = request(Net::HTTP::Post, "appAvailabilities", {}, data, included: filas)
  end
  ruta = "appAvailabilities/#{disponibilidad.fetch('id')}/territoryAvailabilities"
  antes = tiendas(ruta)
  china = antes.fetch("CHN")
  puts "Antes CHN #{china.fetch('attributes').slice('available','contentStatuses')}"
  if china.dig("attributes","available") == true
    request(Net::HTTP::Patch, "territoryAvailabilities/#{china.fetch('id')}", {},
      china.slice("type","id").merge(attributes: {available: false}))
  end
  despues = tiendas(ruta)
  valores = -> (mapa) { mapa.except("CHN").transform_values { |v| v.fetch("attributes").slice("available","releaseDate","preOrderEnabled") } }
  abort("Revisar el resto de territorios") unless valores.call(antes) == valores.call(despues)
  puts "Verificados #{despues.size - 1} territorios sin cambios"
  puts "Después CHN #{despues.fetch('CHN').fetch('attributes').slice('available','contentStatuses')}"
  abort("Cambio pendiente") unless despues.dig("CHN","attributes","available") == false
  seleccion = despues.select { |_, f| f.dig("attributes","available") }.keys
  puts "Seleccionados #{seleccion.size} de #{paises.size}, ausentes #{(paises - seleccion).sort.join(',')}"
  abort("Selección distinta") unless seleccion.sort == (paises - ["CHN"]).sort
  get("apps/#{id}/subscriptionGroups").each do |g|
    get("subscriptionGroups/#{g['id']}/subscriptions").each do |s|
      get("subscriptions/#{s['id']}/planAvailabilities").each do |plan|
        paises = get("subscriptionPlanAvailabilities/#{plan['id']}/availableTerritories", {"limit"=>200}).map { |r| r["id"] }
        puts "#{s.dig('attributes','productId')} países #{paises.size} ESP #{paises.include?('ESP')} CHN #{paises.include?('CHN')}"
      end
    end
  end
end
