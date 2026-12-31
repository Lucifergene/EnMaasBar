# The repository has not been published yet. Replace OWNER/REPO when the
# GitHub repository is created; the bump script does this automatically.
class Enmaas < Formula
  GITHUB_REPO = "Lucifergene/EnMaasBar".freeze

  desc "Personal EnMaaS usage CLI"
  homepage "https://github.com/#{GITHUB_REPO}"
  version "0.0.0"
  license "Apache-2.0"

  depends_on macos: :sonoma

  on_macos do
    if Hardware::CPU.arm?
      # scripts/tap-bump.sh replaces the placeholder digests at release time.
      url "https://github.com/#{GITHUB_REPO}/releases/download/v#{version}/enmaas-v#{version}-macos-arm64.tar.gz"
      sha256 "0000000000000000000000000000000000000000000000000000000000000001"
    else
      url "https://github.com/#{GITHUB_REPO}/releases/download/v#{version}/enmaas-v#{version}-macos-x86_64.tar.gz"
      sha256 "0000000000000000000000000000000000000000000000000000000000000002"
    end
  end

  on_linux do
    if Hardware::CPU.arm?
      url "https://github.com/#{GITHUB_REPO}/releases/download/v#{version}/enmaas-v#{version}-linux-arm64.tar.gz"
      sha256 "0000000000000000000000000000000000000000000000000000000000000003"
    else
      url "https://github.com/#{GITHUB_REPO}/releases/download/v#{version}/enmaas-v#{version}-linux-x86_64.tar.gz"
      sha256 "0000000000000000000000000000000000000000000000000000000000000004"
    end
  end

  def install
    bin.install "enmaas"
  end

  test do
    assert_match "usage: enmaas status",
                 shell_output("#{bin}/enmaas 2>&1", 1)
  end
end
