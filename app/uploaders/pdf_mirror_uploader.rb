# A copy of an official PDF (notification, admit card notice) for when the official site is down. PDFs only,
# checked by their first bytes, at most 20 MB.
class PdfMirrorUploader < CarrierWave::Uploader::Base
  def store_dir
    "uploads/#{model.class.to_s.underscore}/#{mounted_as}/#{model.id}"
  end

  def extension_allowlist
    %w[pdf]
  end

  def content_type_allowlist
    %w[application/pdf]
  end

  def size_range
    1..(20.megabytes)
  end

  process :check_pdf_signature

  private

  def check_pdf_signature
    header = File.open(current_path, "rb") { |file| file.read(5) }
    raise CarrierWave::IntegrityError, "is not a PDF" unless header == "%PDF-"
  end
end
