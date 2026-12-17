# Ficha española y catálogo en borrador. Solo España, sin ofertas ni envío a revisión.
require "bigdecimal"
def preparar_premium(id, versiones)
  v = versiones.find { |f| f.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" && f.dig("attributes","versionString") == "1.0" }
  abort("Falta el borrador") unless v
  ruta = "appStoreVersions/#{v['id']}"
  loc = get("#{ruta}/appStoreVersionLocalizations").find { |f| f.dig("attributes","locale") == "es-ES" }
  completar(v, {"copyright" => "2026 Intelia Solutions, S.L."})
  completar(loc, {"supportUrl" => "https://intelia-group.com/#contacto"})
  grupos = get("apps/#{id}/subscriptionGroups")
  grupo = grupos.find { |g| g.dig("attributes","referenceName") == "Rico Premium" }
  abort("Revisar el catálogo existente") if !grupo && !grupos.empty?
  grupo ||= crear("subscriptionGroups", {referenceName: "Rico Premium"}, "app", {"type"=>"apps","id"=>id})
  base = "subscriptionGroups/#{grupo['id']}"
  unless get("#{base}/subscriptionGroupLocalizations").any? { |l| l.dig("attributes","locale") == "es-ES" }
    crear("subscriptionGroupLocalizations", {locale: "es-ES", name: "Rico Premium"}, "subscriptionGroup", grupo)
  end
  planes = [["anual","ONE_YEAR","19.99",1], ["mensual","ONE_MONTH","2.99",1]]
  planes.map do |nombre, periodo, precio, nivel|
    producto = "es.rico.app.premium.#{nombre}"
    plan = get("#{base}/subscriptions").find { |f| f.dig("attributes","productId") == producto }
    plan ||= crear("subscriptions", {name: "Rico Premium #{nombre}", productId: producto,
      subscriptionPeriod: periodo}, "group", grupo)
    abort("Periodo distinto") unless plan.dig("attributes","subscriptionPeriod") == periodo
    sub = "subscriptions/#{plan['id']}"
    puts "#{producto} #{plan.dig('attributes','state')}"
    unless get("#{sub}/subscriptionLocalizations").any? { |l| l.dig("attributes","locale") == "es-ES" }
      crear("subscriptionLocalizations", {locale: "es-ES", name: "Rico Premium #{nombre}",
        description: "Más fotos, más listas y estadísticas anuales."}, "subscription", plan)
    end
    [sub, plan, producto, precio]
  end.each do |sub, plan, producto, precio|
    abort("Solo se pueden configurar borradores") unless %w[MISSING_METADATA READY_TO_SUBMIT].include?(plan.dig("attributes","state"))
    # El contenido es idéntico. Solo varía el periodo del plan.
    if plan.dig("attributes","groupLevel") != 1
      actualizar(plan, groupLevel: 1)
      abort("Revisar el nivel de Premium") unless get(sub).dig("attributes","groupLevel") == 1
    end
    formatos = get("#{sub}/planAvailabilities")
    unless formatos.any? { |f| f.dig("attributes","planType") == "UPFRONT" }
      rel = {subscription: {data: plan.slice("type","id")}, availableTerritories: {data: [{type: "territories", id: "ESP"}]}}
      request(Net::HTTP::Post, "subscriptionPlanAvailabilities", {}, {type: "subscriptionPlanAvailabilities",
        attributes: {planType: "UPFRONT", availableInNewTerritories: false}, relationships: rel})
    end
    filtro = {"filter[territory]"=>"ESP", "filter[planType]"=>"UPFRONT"}
    punto = get("#{sub}/pricePoints", filtro.merge("limit"=>8000)).find { |p| BigDecimal(p.dig("attributes","customerPrice")) == BigDecimal(precio) }
    abort("No se encontró el importe autorizado") unless punto
    if get("#{sub}/prices", filtro).empty?
      relaciones = {subscription: {data: plan.slice("type","id")}, subscriptionPricePoint: {data: punto.slice("type","id")}}
      request(Net::HTTP::Post, "subscriptionPrices", {}, {type: "subscriptionPrices", attributes: {planType: "UPFRONT"}, relationships: relaciones})
    end
    verificado = get("#{sub}/prices", filtro.merge("filter[subscriptionPricePoint]"=>punto["id"]))
    abort("Revisar precio existente") if verificado.empty?
    puts "#{producto} España EUR #{precio} verificado"
  end
end
