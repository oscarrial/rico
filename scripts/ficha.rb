# Solo escribe en un borrador de iOS en preparación. Sin borrar, publicar ni enviar a revisión.
require "digest"

def crear(tipo, atributos, relacion, padre)
  data = {type: tipo, attributes: atributos,
          relationships: {relacion => {data: padre.slice("type", "id")}}}
  request(Net::HTTP::Post, tipo, {}, data)
end

def actualizar(fila, atributos)
  path = "#{fila.fetch('type')}/#{fila.fetch('id')}"
  request(Net::HTTP::Patch, path, {}, fila.slice("type", "id").merge(attributes: atributos))
end

def completar(fila, campos)
  vacios = campos.select { |k, _| fila["attributes"][k].to_s.empty? }
  return if vacios.empty?
  actual = actualizar(fila, vacios)
  abort("Revisar campos guardados") unless vacios.all? { |k, v| actual["attributes"][k] == v }
  puts "Guardado en borrador: #{vacios.keys.join(', ')}"
end

def subir_captura(grupo, nombre, bytes)
  fila = crear("appScreenshots", {fileName: nombre, fileSize: bytes.bytesize}, "appScreenshotSet", grupo)
  transferir(fila, nombre, bytes)
  actualizar(fila, uploaded: true, sourceFileChecksum: Digest::MD5.hexdigest(bytes))
  puts "Transferida #{nombre}"
end

def transferir(fila, nombre, bytes)
  fila.fetch("attributes").fetch("uploadOperations").each do |op|
    url = URI(op.fetch("url"))
    abort("Operación de subida inesperada") unless url.scheme == "https" && op["method"] == "PUT"
    req = Net::HTTP::Put.new(url)
    op.fetch("requestHeaders").each { |h| req[h.fetch("name")] = h.fetch("value") }
    req.body = bytes.byteslice(op.fetch("offset"), op.fetch("length"))
    res = Net::HTTP.start(url.host, url.port, use_ssl: true) { |http| http.request(req) }
    abort("Transferencia incompleta #{nombre}") unless res.is_a?(Net::HTTPSuccess)
  end
end

def preparar(id, versiones, solo_texto: false)
  editables = versiones.select { |v| v.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" }
  abort("Se requiere una sola versión iOS en preparación") unless editables.one?
  version = editables.first
  abort("Versión imprevista") unless version.dig("attributes","versionString") == "1.0"
  loc = get("appStoreVersions/#{version['id']}/appStoreVersionLocalizations").find { |v| v.dig("attributes","locale") == "es-ES" }
  abort("Falta la localización es-ES") unless loc
  texto = JSON.parse(File.read("marketing/app-store/es-ES.json"))
  if solo_texto
    if version.dig("attributes","releaseType") == "AFTER_APPROVAL"
      actualizar(version, releaseType: "MANUAL")
      puts "Publicación manual"
    end
    completar(loc, texto.slice("description","keywords","promotionalText"))
    detalle = get("appStoreVersions/#{version['id']}/appStoreReviewDetail")
    notas = File.read("marketing/app-store/revision.txt").strip
    if detalle
      completar(detalle, {"notes" => notas})
    else
      crear("appStoreReviewDetails", {notes: notas, demoAccountRequired: true}, "appStoreVersion", version)
      puts "Notas de revisión guardadas"
    end
    info = get("apps/#{id}/appInfos").find { |v| v.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" }
    if info
      if get("appInfos/#{info['id']}/primaryCategory").nil?
        cat = get("appCategories/FOOD_AND_DRINK")
        request(Net::HTTP::Patch, "appInfos/#{info['id']}", {}, info.slice("type","id").merge(
          relationships: {primaryCategory: {data: cat.slice("type","id")}}))
        puts "Categoría Comida y bebida"
      end
      idioma = get("appInfos/#{info['id']}/appInfoLocalizations").find { |v| v.dig("attributes","locale") == "es-ES" }
      completar(idioma, texto.slice("subtitle")) if idioma
    end
    return
  end
  imagenes = {}
  File.readlines("marketing/app-store/capturas.txt", chomp: true).each_with_index do |nombre, i|
    abort("Nombre incorrecto") unless nombre.match?(/^[a-z]+-(light|dark)$/)
    path = "build/ficha/capturas/#{nombre}.png"
    abort("Archivo inesperado") if File.symlink?(path)
    bytes = File.binread(path)
    size = bytes.byteslice(16, 8).unpack("NN")
    abort("PNG no válido #{nombre}") unless bytes.start_with?([137,80,78,71,13,10,26,10].pack("C*")) &&
      [[1320,2868],[1290,2796],[1260,2736]].include?(size) && bytes.getbyte(25) == 2
    imagenes["0#{i+1}-#{nombre}.png"] = bytes
  end
  abort("Número de capturas incorrecto") unless (1..10).cover?(imagenes.size)
  tipo = "APP_IPHONE_67"
  ruta = "appStoreVersionLocalizations/#{loc['id']}"
  grupo = get("#{ruta}/appScreenshotSets").find { |g| g.dig("attributes","screenshotDisplayType") == tipo }
  existentes = grupo ? get("appScreenshotSets/#{grupo['id']}/appScreenshots") : []
  existentes.each do |e|
    a = e.fetch("attributes")
    datos = imagenes[a["fileName"]]
    abort("El grupo ya contiene otras capturas. Se conservan.") unless datos && Digest::MD5.hexdigest(datos) == a["sourceFileChecksum"]
  end
  grupo ||= crear("appScreenshotSets", {screenshotDisplayType: tipo}, "appStoreVersionLocalization", loc)
  imagenes.each do |nombre, bytes|
    next if existentes.any? { |e| e.dig("attributes","fileName") == nombre }
    subir_captura(grupo, nombre, bytes)
  end
  18.times do
    filas = get("appScreenshotSets/#{grupo['id']}/appScreenshots")
    estados = filas.map { |f| f.dig("attributes","assetDeliveryState","state") }
    abort("Apple rechazó una captura") if estados.include?("FAILED")
    if estados.count("COMPLETE") == imagenes.size
      puts "Capturas en estado COMPLETE: #{imagenes.size}"
      return
    end
    sleep 5
  end
  abort("Procesamiento aún sin verificar")
end
