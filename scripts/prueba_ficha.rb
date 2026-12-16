# Ensayo local, sin red ni credenciales.
puts "SIMULACIÓN SIN CONEXIÓN"
require "tmpdir"
require "json"
require_relative "ficha"

def get(path)
  case path
  when /appStoreVersionLocalizations$/ then [{"type"=>"appStoreVersionLocalizations","id"=>"es","attributes"=>{"locale"=>"es-ES","description"=>"original"}}]
  when /appScreenshotSets$/ then []
  when /appInfos$/ then []
  when /appScreenshots$/ then $subidas.map { {"attributes"=>{"assetDeliveryState"=>{"state"=>"COMPLETE"}}} }
  else raise path
  end
end

def actualizar(fila, atributos)
  raise if atributos.key?("description") || atributos.keys.sort != %w[keywords promotionalText]
  fila.merge("attributes"=>atributos)
end

def crear(tipo, _, _, _padre)
  raise unless tipo == "appScreenshotSets"
  {"id"=>"grupo"}
end

def subir_captura(grupo, nombre, _bytes)
  raise unless grupo["id"] == "grupo"
  $subidas << nombre
end

$subidas = []
Dir.mktmpdir do |dir|
  FileUtils.mkdir_p("#{dir}/marketing")
  FileUtils.cp_r("marketing/app-store", "#{dir}/marketing")
  Dir.chdir(dir) do
    FileUtils.mkdir_p("build/ficha/capturas")
    nombres = File.readlines("marketing/app-store/capturas.txt", chomp: true)
    nombres.each do |n|
      File.binwrite("build/ficha/capturas/#{n}.png", [137,80,78,71,13,10,26,10].pack("C*") + 0.chr * 8 + [1320,2868,8,2].pack("NNCC"))
    end
    preparar("app", [{"id"=>"v","attributes"=>{"appStoreState"=>"PREPARE_FOR_SUBMISSION","versionString"=>"1.0"}}])
    raise unless $subidas.size == nombres.size
  end
end
