# The repository has not been published yet. Replace OWNER/REPO when the
# GitHub repository is created; the bump script does this automatically.
github_repo = "Lucifergene/EnMaasBar"

cask "enmaas-menubar" do
  version "0.0.0"
  # scripts/tap-bump.sh replaces this placeholder digest at release time.
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/#{github_repo}/releases/download/v#{version}/EnMaaSMenuBar-v#{version}-macos-universal.zip"
  name "EnMaasBar"
  desc "Personal EnMaaS usage and budget monitor"
  homepage "https://github.com/#{github_repo}"

  depends_on macos: :sonoma

  app "EnMaaSMenuBar.app"

  caveats <<~EOS
    This app is ad-hoc signed. If Gatekeeper blocks the first launch, try
    right-clicking EnMaaSMenuBar.app and choosing Open, or clear quarantine
    with:

      xattr -d com.apple.quarantine /Applications/EnMaaSMenuBar.app

    After a cask upgrade moves or replaces the app, open it once and
    re-add any desktop widgets that do not follow the new bundle.
  EOS
end
