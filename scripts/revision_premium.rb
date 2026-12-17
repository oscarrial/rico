# Solo capturas de revisión, nunca imágenes públicas ni envíos a revisión.
def adjuntar_premium(id, versiones)
  abort("Falta el borrador 1.0") unless versiones.any? { |v|
    v.dig("attributes","appStoreState") == "PREPARE_FOR_SUBMISSION" &&
    v.dig("attributes","versionString") == "1.0"
  }
  grupo = get("apps/#{id}/subscriptionGroups").find { |g| g.dig("attributes","referenceName") == "Rico Premium" }
  planes = get("subscriptionGroups/#{grupo.fetch('id')}/subscriptions")
  nombre = "premium-light.png"
  bytes = File.binread("build/ficha/capturas/#{nombre}")
  abort("Captura inesperada") unless bytes[16,8].unpack("NN") == [1320,2868]
  suma = Digest::MD5.hexdigest(bytes)
  %w[mensual anual].each do |periodo|
    plan = planes.find { |p| p.dig("attributes","productId") == "es.rico.app.premium.#{periodo}" }
    abort("Revisar el catálogo") unless %w[MISSING_METADATA READY_TO_SUBMIT].include?(plan&.dig("attributes","state"))
    ruta = "subscriptions/#{plan.fetch('id')}"
    captura = get("#{ruta}/appStoreReviewScreenshot")
    captura ||= crear("subscriptionAppStoreReviewScreenshots",
      {fileName: nombre, fileSize: bytes.bytesize}, "subscription", plan)
    if captura.dig("attributes","assetDeliveryState","state") == "AWAITING_UPLOAD"
      abort("Carga previa distinta") unless captura.dig("attributes","fileName") == nombre && captura.dig("attributes","fileSize") == bytes.bytesize
      transferir(captura, nombre, bytes)
      actualizar(captura, uploaded: true, sourceFileChecksum: suma)
    end
    12.times do
      captura = get("#{ruta}/appStoreReviewScreenshot")
      break if %w[COMPLETE FAILED].include?(captura&.dig("attributes","assetDeliveryState","state"))
      sleep 3
    end
    estado = captura&.dig("attributes","assetDeliveryState","state")
    puts "Captura #{periodo}: #{estado}"
    abort("Comprobar imagen en Apple") unless estado == "COMPLETE"
    completar(plan, {"reviewNote" => "Open the account screen and select Rico Premium. Both plans appear on the same screen. The attached simulator screenshot uses the Spanish prices for review. Purchases and restoration use StoreKit."})
    puts "Plan #{periodo}: #{get(ruta).dig('attributes','state')}"
  end
end
