# Solo coloca ilustraciones en los espacios vacíos de la ficha española en preparación.
def cargar_arte(id, versiones)
  v = versiones.find { |f| f.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" && f.dig("attributes","versionString") == "1.0" }
  abort("Falta el borrador") unless v
  loc = get("appStoreVersions/#{v['id']}/appStoreVersionLocalizations").find { |f| f.dig("attributes","locale") == "es-ES" }
  abort("Falta la localización") unless loc
  biblioteca = get("apps/#{id}/assetLibrary")
  ruta = "appAssetLibraries/#{biblioteca.fetch('id')}/images"
  espacios = "appStoreVersionLocalizations/#{loc.fetch('id')}/placements"
  {"cabecera"=>"PRODUCT_PAGE_HEADER_ASSET", "busqueda"=>"APP_STORE_SEARCH_RESULTS_ASSET"}.each do |nombre, tipo|
    next if get(espacios).any? { |e| e.dig("attributes","placementType") == tipo }
    bytes = File.binread("marketing/app-store/#{nombre}.png")
    ref = "Rico #{nombre} #{Digest::SHA256.hexdigest(bytes)[0,10]}"
    imagen = get(ruta, {"filter[category]"=>"CREATIVE_ASSETS"}).find { |a| a.dig("attributes","referenceName") == ref }
    imagen ||= crear("appAssetLibraryImages", {category: "CREATIVE_ASSETS", fileName: "#{nombre}.png",
                      fileSize: bytes.bytesize, referenceName: ref}, "assetLibrary", biblioteca)
    path = "appAssetLibraryImages/#{imagen.fetch('id')}"
    if imagen.dig("attributes","state") == "AWAITING_UPLOAD"
      transferir(imagen, nombre, bytes)
      actualizar(imagen, uploaded: true)
    end
    30.times do
      imagen = get(path)
      break unless %w[AWAITING_UPLOAD UPLOAD_COMPLETE PROCESSING].include?(imagen.dig("attributes","state"))
      sleep 3
    end
    estado = imagen.dig("attributes","state")
    puts "#{nombre} #{estado} #{imagen.dig('attributes','specId')}"
    abort("Imagen pendiente de validación") unless %w[COMPLETE PREPARE_FOR_SUBMISSION READY_FOR_REVIEW APPROVED].include?(estado)
    data = {type: "appAssetLibraryPlacements", attributes: {placementType: tipo},
            relationships: {image: {data: imagen.slice("type","id")}, appStoreVersionLocalization: {data: loc.slice("type","id")}}}
    request(Net::HTTP::Post, "appAssetLibraryPlacements", {}, data)
  end
  get(espacios).each { |e| puts e["attributes"].slice("placementType","state") }
end
