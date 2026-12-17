# Gestiona el borrador de Rico sin registrar credenciales ni datos de contacto.
require "openssl"
require "json"
require "net/http"
require "base64"

def b64(value)
  Base64.urlsafe_encode64(value, padding: false)
end

key = OpenSSL::PKey.read(ENV.fetch("ASC_KEY_P8"))
head = {alg: "ES256", typ: "JWT", kid: ENV.fetch("ASC_KEY_ID")}
body = {iss: ENV.fetch("ASC_ISSUER_ID"), exp: Time.now.to_i + 600, aud: "appstoreconnect-v1"}
msg = [head, body].map { |v| b64(v.to_json) }.join(".")
der = key.sign("SHA256", msg)
sig = OpenSSL::ASN1.decode(der).value.map { |v| v.value.to_s(2).rjust(32, 0.chr) }.join
TOKEN = msg + "." + b64(sig)

def request(method, path, query = {}, data = nil, included: nil)
  version = path.start_with?("appAvailabilities/") || path == "appAvailabilities" ? "v2" : "v1"
  version = "v3" if path.start_with?("appPricePoints/")
  url = URI("https://api.appstoreconnect.apple.com/#{version}/" + path)
  url.query = URI.encode_www_form(query) unless query.empty?
  req = method.new(url)
  req["Authorization"] = "Bearer " + TOKEN
  if data
    req["Content-Type"] = "application/json"
    req.body = JSON.generate({data: data, included: included}.compact)
  end
  res = Net::HTTP.start(url.host, url.port, use_ssl: true) { |http| http.request(req) }
  return nil if res.code == "404" && method == Net::HTTP::Get && %w[apps/6825235952/appAvailabilityV2 apps/6825235952/appPriceSchedule].include?(path)
  return nil if res.code == "404" && method == Net::HTTP::Get && path.match?(%r{^subscriptions/[0-9]+/appStoreReviewScreenshot$})
  unless res.is_a?(Net::HTTPSuccess)
    error = JSON.parse(res.body).fetch("errors", []).first || {}
    puts error["detail"].to_s[0,220] if %w[arte excluir_china requisitos].include?(ARGV.first) || (ARGV.first == "premium" && !path.include?("ReviewDetail"))
    abort("#{method} #{path.split('/').last} Apple HTTP #{res.code} #{error['code']} #{error['title']}")
  end
  JSON.parse(res.body).fetch("data")
end

def get(path, query = {})
  request(Net::HTTP::Get, path, query)
end

app = get("apps", {"filter[bundleId]" => "es.rico.app"}).fetch(0)
id = app.fetch("id")
abort("Registro distinto") unless id == "6825235952"
puts "Rico #{id}, idioma #{app.dig('attributes','primaryLocale')}"
versions = get("apps/#{id}/appStoreVersions", {"filter[platform]" => "IOS", "limit" => 3})
if ARGV == ["revision_premium"]
  require_relative "ficha"
  require_relative "revision_premium"
  adjuntar_premium(id, versions)
  exit
end
if ARGV == ["privacidad"]
  require_relative "ficha"
  url = URI("https://intelia-group.com/privacidad-rico.html")
  respuesta = Net::HTTP.get_response(url)
  html = respuesta.body.to_s.dup.force_encoding("UTF-8")
  textos = ["<title>Política de privacidad de Rico", "Borrar mi cuenta", "Supabase", "info@intelia-group.com", "Atajos"]
  unless respuesta.is_a?(Net::HTTPSuccess) && respuesta.content_type == "text/html" &&
         html.valid_encoding? && textos.all? { |texto| html.include?(texto) }
    abort("La política de Rico todavía no está disponible en su URL pública. Apple sigue sin cambios.")
  end
  info = get("apps/#{id}/appInfos").find { |f| f.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" }
  ruta = "appInfos/#{info.fetch('id')}/appInfoLocalizations"
  idioma = -> { get(ruta).find { |f| f.dig("attributes","locale") == "es-ES" } }
  completar(idioma.call, {"privacyPolicyUrl" => url.to_s})
  abort("Verifica la URL ya guardada") unless idioma.call.dig("attributes","privacyPolicyUrl") == url.to_s
  puts "Política de privacidad verificada #{url}"
  exit
end
if ARGV == ["derechos"]
  abort("Se requiere la primera versión en borrador") unless versions.one? && versions.first.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION"
  require_relative "ficha"
  valor = "USES_THIRD_PARTY_CONTENT"
  consultar = -> { get("apps/#{id}", {"fields[apps]"=>"contentRightsDeclaration"}).dig("attributes","contentRightsDeclaration") }
  estado = consultar.call
  puts "Declaración inicial #{estado.inspect}"
  abort("Declaración previa diferente") if estado && estado != valor
  actualizar(app, contentRightsDeclaration: valor) unless estado == valor
  final = nil
  5.times do
    final = consultar.call
    break if final == valor
    sleep 3
  end
  abort("Declaración sin verificar") unless final == valor
  puts "Derechos de contenido verificados #{final}"
  exit
end
if ARGV == ["requisitos"]
  abort("Se requiere la primera versión en borrador") unless versions.one? && versions.first.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION"
  require_relative "ficha"
  require_relative "requisitos"
  precio_gratis(id)
  clasificar(id)
  exit
end
if ARGV == ["excluir_china"]
  require_relative "territorios"
  excluir_china(id)
  exit
end
if ARGV == ["premium"]
  require_relative "ficha"
  require_relative "premium"
  preparar_premium(id, versions)
  exit
end
if ARGV == ["arte"]
  require_relative "ficha"
  require_relative "arte"
  cargar_arte(id, versions)
  exit
end
if ARGV == ["vincular"]
  numero = ENV.fetch("NUMERO")
  abort("Número no válido") unless numero.match?(/^[0-9]+$/)
  v = versions.find { |f| f.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" && f.dig("attributes","versionString") == "1.0" }
  abort("Falta el borrador") unless v
  ruta = "appStoreVersions/#{v['id']}"
  # Para la actualización de enlaces de Rico 1.0, espera como máximo 30 minutos.
  b = nil
  intentos = numero == "61" ? 31 : 1
  intentos.times do |i|
    builds = get("builds", {"filter[app]" => id, "filter[version]" => numero, "filter[processingState]" => "VALID"})
    b = builds.find do |fila|
      !fila.dig("attributes","expired") && get("builds/#{fila['id']}/preReleaseVersion").dig("attributes","version") == "1.0"
    end
    break if b || i == intentos - 1
    puts "Esperando a que Apple valide la compilación #{numero}"
    sleep 60
  end
  v = get(ruta)
  abort("El borrador ha cambiado") unless v.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" &&
    v.dig("attributes","versionString") == "1.0" && v.dig("attributes","releaseType") == "MANUAL"
  abort("Compilación todavía no válida") unless b
  actual = get("#{ruta}/build")
  if actual && actual["id"] != b["id"]
    abort("Hay otra compilación elegida") unless actual.dig("attributes","version") == "24" && numero == "61"
  end
  unless actual && actual["id"] == b["id"]
    request(Net::HTTP::Patch, ruta, {}, v.slice("type","id").merge(relationships: {build: {data: b.slice("type","id")}}))
  end
  abort("No se pudo confirmar la selección") unless get("#{ruta}/build")["id"] == b["id"]
  puts "Compilación elegida #{numero}"
  require_relative "ficha"
  ruta_notas = "builds/#{b['id']}/betaBuildLocalizations"
  nota = get(ruta_notas).find { |f| f.dig("attributes","locale") == "es-ES" }
  texto = File.read("marketing/app-store/testflight.txt").strip
  if nota
    completar(nota, {"whatsNew" => texto})
  else
    crear("betaBuildLocalizations", {locale: "es-ES", whatsNew: texto}, "build", b)
  end
  puts "Notas de TestFlight verificadas" if get(ruta_notas).any? { |f| f.dig("attributes","whatsNew") == texto }
  exit
end
if ARGV == ["preparar_ficha"] || ARGV == ["textos"]
  require_relative "ficha"
  preparar(id, versions, solo_texto: ARGV == ["textos"])
  exit
end
puts get("apps/#{id}", {"fields[apps]"=>"contentRightsDeclaration"})["attributes"].slice("contentRightsDeclaration")
get("apps/#{id}/appInfos").each do |info|
  puts "Categoría #{get("appInfos/#{info['id']}/primaryCategory")&.fetch("id")}"
  puts info["attributes"].slice("appStoreState","state","appInfoState")
  get("appInfos/#{info['id']}/appInfoLocalizations").each do |l|
    puts l["attributes"].slice("name","locale","subtitle","privacyPolicyUrl")
  end
end
versions.each do |v|
  puts "Compilación elegida #{get("appStoreVersions/#{v['id']}/build")&.dig("attributes","version")}"
  puts v["attributes"].slice("versionString", "appStoreState", "releaseType")
  puts "Copyright presente #{!v.dig('attributes','copyright').to_s.empty?}"
  review = get("appStoreVersions/#{v['id']}/appStoreReviewDetail")
  puts "Acceso necesario #{review&.dig('attributes','demoAccountRequired')}"
  campos = %w[contactFirstName contactLastName contactPhone contactEmail demoAccountName demoAccountPassword notes]
  puts "Campos de revisión vacíos #{campos.select { |k| review&.dig('attributes', k).to_s.empty? }.join(', ')}"
  get("appStoreVersions/#{v['id']}/appStoreVersionLocalizations").each do |loc|
    puts loc["attributes"].slice("supportUrl")
    get("appStoreVersionLocalizations/#{loc['id']}/placements", {"include"=>"image"}).each do |e|
      next if e.dig("attributes","placementType") == "APP_SCREENSHOT"
      puts e["attributes"].slice("placementType","state")
      imagen = e.dig("relationships","image","data","id")
      if imagen
        datos = get("appAssetLibraryImages/#{imagen}").fetch("attributes")
        puts datos.slice("referenceName","fileName","state")
      end
    end
    a = loc["attributes"]
    puts "#{a['locale']} campos presentes #{a.select { |_, val| !val.to_s.empty? }.keys.join(', ')}"
    get("appStoreVersionLocalizations/#{loc['id']}/appScreenshotSets").each do |set|
      puts "#{set.dig('attributes','screenshotDisplayType')} #{get("appScreenshotSets/#{set['id']}/appScreenshots").size} capturas"
    end
  end
end
get("builds", {"filter[app]" => id, "sort" => "-uploadedDate", "limit" => 3, "include" => "preReleaseVersion"}).each do |b|
  puts b["attributes"].slice("version", "processingState", "expired")
end
grupos = get("apps/#{id}/subscriptionGroups")
puts "Grupos de suscripción #{grupos.size}"
grupos.each do |g|
  puts "Grupo #{g.dig('attributes','referenceName')}"
  base = "subscriptionGroups/#{g['id']}"
  get("#{base}/subscriptionGroupLocalizations").each { |l| puts l["attributes"].slice("locale","name","state") }
  get("#{base}/subscriptions").each do |plan|
    puts plan["attributes"].slice("productId","state","groupLevel","subscriptionPeriod","name","marketSettings")
    sub = "subscriptions/#{plan['id']}"
    get("#{sub}/subscriptionLocalizations").each { |l| puts l["attributes"].slice("locale","name","state","description") }
    get("#{sub}/planAvailabilities").each do |a|
      paises = get("subscriptionPlanAvailabilities/#{a['id']}/availableTerritories")
      puts "Plan #{a.dig('attributes','planType')} en #{paises.map { |t| t['id'] }.join(', ')}"
    end
    puts get("#{sub}/appStoreReviewScreenshot")&.dig("attributes","assetDeliveryState","state")
  end
end

# Las cargas aún en procesamiento no siempre aparecen en /builds.
get("apps/#{id}/buildUploads", {"limit"=>50, "sort"=>"-uploadedDate"}).each do |upload|
  estado = upload.dig("attributes","state")
  puts "Carga #{upload.dig('attributes','cfBundleVersion')}: #{estado&.fetch('state', nil)}"
  Array(estado&.fetch("errors", nil)).each { |e| puts e.slice("code","description") }
end
