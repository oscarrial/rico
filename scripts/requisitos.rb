# La descarga es gratuita. Las tarifas de Premium se administran por separado.
require "bigdecimal"

def precio_gratis(id)
  ruta = "apps/#{id}/appPriceSchedule"
  tarifa = get(ruta)
  unless tarifa
    puntos = get("apps/#{id}/appPricePoints", {"filter[territory]"=>"ESP", "limit"=>200})
    gratis = puntos.find { |p| BigDecimal(p.dig("attributes","customerPrice")).zero? }
    abort("No se encontró el precio gratuito") unless gratis
    precio = {type: "appPrices", id: "${gratis}", attributes: {startDate: nil, endDate: nil},
              relationships: {appPricePoint: {data: gratis.slice("type","id")}}}
    datos = {type: "appPriceSchedules", relationships: {app: {data: {type: "apps", id: id}},
      baseTerritory: {data: {type: "territories", id: "ESP"}}, manualPrices: {data: [precio.slice(:type,:id)]}}}
    request(Net::HTTP::Post, "appPriceSchedules", {}, datos, included: [precio])
    tarifa = get(ruta)
  end
  base = "appPriceSchedules/#{tarifa.fetch('id')}"
  territorio = get("#{base}/baseTerritory").fetch("id")
  filas = get("#{base}/manualPrices", {"filter[territory]"=>territorio, "include"=>"appPricePoint"})
  filas.each do |f|
    punto = f.dig("relationships","appPricePoint","data","id")
    valor = get("appPricePoints/#{punto}").dig("attributes","customerPrice")
    puts "Descarga #{territorio} #{valor}"
  end
end

def clasificar(id)
  info = get("apps/#{id}/appInfos").find { |f| f.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" }
  ruta = "appInfos/#{info.fetch('id')}/ageRatingDeclaration"
  declaracion = get(ruta)
  campos = %w[advertising datingAndRelationships gambling healthOrWellnessTopics lootBox messagingAndChat
    parentalControls ageAssurance sharedLocation socialMedia socialMediaAgeRestricted unrestrictedWebAccess
    userGeneratedContent].to_h { |k| [k, false] }
  %w[contests gamblingSimulated gunsOrOtherWeapons medicalOrTreatmentInformation profanityOrCrudeHumor
    sexualContentGraphicAndNudity sexualContentOrNudity horrorOrFearThemes matureOrSuggestiveThemes
    violenceCartoonOrFantasy violenceRealisticProlongedGraphicOrSadistic violenceRealistic].each { |k| campos[k] = "NONE" }
  # Referencia puntual en el selector de categorías del mapa.
  campos["alcoholTobaccoOrDrugUseOrReferences"] = "INFREQUENT"
  campos["ageRatingOverrideV2"] = "NONE"
  faltan = campos.select { |k, _| declaracion.dig("attributes",k).nil? }
  actualizar(declaracion, faltan) unless faltan.empty?
  final = get(ruta).fetch("attributes")
  puts "Clasificación: sin respuesta #{campos.keys.select { |k| final[k].nil? }}"
  puts "Respuestas diferentes #{campos.select { |k,v| final[k] != v }.keys}"
  puts get("appInfos/#{info['id']}").fetch("attributes").slice("appStoreAgeRating","appStoreAgeRatingV2")
end
