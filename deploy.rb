#!/opt/homebrew/opt/ruby/bin/ruby
# Usage (from any Flutter app directory):
#   ruby /path/to/workbench/deploy.rb <macos|ios> [--force|-f] [--from-install]
# Or from a sibling app: ruby ../workbench/deploy.rb ios


Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

require 'digest'
require 'fileutils'
require 'find'
require 'json'
require 'open3'
require 'uri'
require 'yaml'

require_relative 'xcodebuild_error_capture'

# Finds the Dart files of local path packages that an app can compile, by
# following import / export / part directives from the app's own sources.
# Mirrors lib/projects/dart_import_reachability.dart: both must pick the same
# files or the deploy skip check and the Workbench "Changed" status disagree.
class DartImportReachability
  DIRECTIVE = /^\s*(?:import|export|part)\s+r?['"]([^'"]+)['"]([^;]*);/
  CONDITIONAL_URI = /\bif\s*\([^)]*\)\s*['"]([^'"]+)['"]/

  def initialize(app_package_root, local_dependency_roots)
    @app_package_root = app_package_root
    @followable_roots = [app_package_root] + local_dependency_roots
  end

  # Absolute paths of every Dart file reachable from entry_file_paths, or nil
  # when the app never ran pub get (no package_config.json): callers then
  # treat every Dart file as reachable.
  def reachable_from(entry_file_paths)
    library_directory_by_package_name = read_library_directories
    return nil unless library_directory_by_package_name

    reachable_file_paths = {}
    pending_file_paths = entry_file_paths.dup
    until pending_file_paths.empty?
      file_path = pending_file_paths.pop
      next if reachable_file_paths.key?(file_path)
      reachable_file_paths[file_path] = true
      directive_uris_in(file_path).each do |directive_uri|
        imported = resolve(directive_uri, file_path, library_directory_by_package_name)
        next unless imported && within_followable_root?(imported)
        pending_file_paths << imported
      end
    end
    reachable_file_paths.keys
  end

  private

  def within_followable_root?(file_path)
    @followable_roots.any? { |root| file_path.start_with?("#{root}#{File::SEPARATOR}") }
  end

  def directive_uris_in(file_path)
    source = File.binread(file_path).force_encoding(Encoding::UTF_8).scrub
    source.scan(DIRECTIVE).flat_map do |directive_uri, tail|
      [directive_uri] + tail.scan(CONDITIONAL_URI).flatten
    end
  rescue SystemCallError
    []
  end

  def resolve(directive_uri, importing_file_path, library_directory_by_package_name)
    return nil if directive_uri.start_with?("dart:")
    if directive_uri.start_with?("package:")
      package_name, *segments = directive_uri.delete_prefix("package:").split("/")
      library_directory = library_directory_by_package_name[package_name]
      return nil unless library_directory
      return File.expand_path(File.join(library_directory, *segments))
    end
    return nil if directive_uri.match?(/\A[a-z][a-z0-9+.-]*:/i)
    File.expand_path(directive_uri, File.dirname(importing_file_path))
  end

  def read_library_directories
    config_file = File.join(@app_package_root, ".dart_tool", "package_config.json")
    return nil unless File.exist?(config_file)
    config_directory = File.dirname(config_file)
    JSON.parse(File.read(config_file)).fetch("packages").to_h do |package_entry|
      root_uri = package_entry.fetch("rootUri")
      package_root =
        if root_uri.start_with?("file://")
          URI.decode_www_form_component(URI.parse(root_uri).path)
        else
          File.expand_path(URI.decode_www_form_component(root_uri), config_directory)
        end
      [
        package_entry.fetch("name"),
        File.expand_path(File.join(package_root, package_entry.fetch("packageUri", ""))),
      ]
    end
  end
end

class LocalPathDependencyClosure
  def initialize(root_package_path)
    @root_package_path = File.expand_path(root_package_path)
  end

  def resolve
    root_pubspec = read_pubspec(@root_package_path)
    return [] unless root_pubspec

    @root_dependency_overrides = dependency_constraints(
      root_pubspec,
      "dependency_overrides"
    )
    visited_package_roots = { @root_package_path => true }
    local_package_roots = []
    visit_dependencies_declared_by(
      @root_package_path,
      visited_package_roots,
      local_package_roots
    )
    local_package_roots.sort
  end

  private

  def visit_dependencies_declared_by(
    declaring_package_root,
    visited_package_roots,
    local_package_roots
  )
    pubspec = read_pubspec(declaring_package_root)
    return unless pubspec

    local_dependency_roots(pubspec, declaring_package_root).each do |dependency_root|
      next if visited_package_roots[dependency_root]

      visited_package_roots[dependency_root] = true
      local_package_roots << dependency_root
      visit_dependencies_declared_by(
        dependency_root,
        visited_package_roots,
        local_package_roots
      )
    end
  end

  def local_dependency_roots(pubspec, declaring_package_root)
    dependency_constraints(pubspec, "dependencies").filter_map do |dependency_name, declared_constraint|
      overridden = @root_dependency_overrides.key?(dependency_name)
      effective_constraint = overridden ? @root_dependency_overrides[dependency_name] : declared_constraint
      next unless effective_constraint.is_a?(Hash)

      dependency_path = effective_constraint["path"]
      next unless dependency_path.is_a?(String)

      base_root = overridden ? @root_package_path : declaring_package_root
      File.expand_path(dependency_path, base_root)
    end.sort
  end

  def dependency_constraints(pubspec, section_name)
    section = pubspec[section_name]
    section.is_a?(Hash) ? section : {}
  end

  def read_pubspec(package_root)
    pubspec_path = File.join(package_root, "pubspec.yaml")
    return unless File.file?(pubspec_path)

    pubspec = YAML.safe_load(File.read(pubspec_path), aliases: true)
    if pubspec.is_a?(Hash)
      pubspec
    else
      nil
    end
  end
end

class Deployer
  def initialize(force:, from_install: false)
    @force = force
    @from_install = from_install
  end

  def run
    if @from_install
      resume_from_install
      return
    end
    unless @force
      phase 'checking'
      unless source_changed?
        phase 'skipped'
        puts "No changes (use --force to redeploy anyway)"
        return
      end
    end
    phase 'resolving'
    resolve_dependencies
    deploy
  end

  def source_hash
    @source_hash ||= Digest::MD5.hexdigest(
      source_files.filter_map { |file_path| File.read(file_path) rescue nil }.join
    )
  end

  private

  def phase(id)
    puts "DEPLOY_PHASE:#{id}"
    $stdout.flush
  end

  # Install the build already on disk. Skips the change check, pub get, and
  # compile — used when the last deploy failed at install.
  def resume_from_install
    phase 'installing'
    install_existing_build
    phase 'recording'
    save_hash
    phase 'done'
    puts finished_message
  end

  # Only `flutter pub get` when dependency manifests change. Keeps build/
  # warm — never `flutter clean` on the happy path.
  def resolve_dependencies
    unless dependency_manifest_changed?
      puts "Dependencies unchanged, skipping flutter pub get"
      return
    end
    shell! "flutter pub get"
    save_dependency_manifest_hash
  end

  def dependency_manifest_changed?
    dependency_manifest_hash != last_dependency_manifest_hash
  end

  def last_dependency_manifest_hash
    File.read(dependency_hash_file).strip if File.exist?(dependency_hash_file)
  end

  def save_dependency_manifest_hash
    File.write(dependency_hash_file, dependency_manifest_hash)
  end

  def dependency_manifest_hash
    @dependency_manifest_hash ||= Digest::MD5.hexdigest(
      dependency_manifest_files.filter_map { |file_path| File.read(file_path) rescue nil }.join
    )
  end

  # pubspec.yaml inputs only (not pubspec.lock — lock is an output of pub get).
  def dependency_manifest_files
    ([File.expand_path("pubspec.yaml")] + local_dependency_roots.map do |package_root|
      File.join(package_root, "pubspec.yaml")
    end).select { |file_path| File.file?(file_path) }.sort
  end

  def dependency_hash_file
    ".deploy_pub_deps_hash"
  end

  def source_changed?
    source_hash != last_deployed_hash
  end

  def last_deployed_hash
    File.read(hash_file).strip if File.exist?(hash_file)
  end

  def save_hash
    @source_hash = nil
    File.write(hash_file, source_hash)
  end

  def source_files
    app_source_files = source_search_paths.flat_map do |source_path|
      files_under(File.expand_path(source_path), package_root: File.expand_path("."))
    end
    reachable_dart_files = DartImportReachability.new(
      File.expand_path("."), local_dependency_roots
    ).reachable_from(app_source_files.select { |file_path| file_path.end_with?(".dart") })
    dependency_source_files = local_dependency_roots.flat_map do |package_root|
      files_under(package_root, package_root: package_root).select do |file_path|
        reachable_dart_files.nil? ||
          !file_path.end_with?(".dart") ||
          reachable_dart_files.include?(file_path)
      end
    end
    (app_source_files + dependency_source_files).uniq.sort
  end

  VOLATILE_PATH_SEGMENTS = %w[
    .dart_tool
    .git
    .idea
    .vscode
    build
    Pods
    node_modules
  ].freeze

  def files_under(path, package_root:)
    return [] unless File.exist?(path)
    return [path] unless File.directory?(path)
    Find.find(path).select do |file_path|
      next false unless File.file?(file_path)
      relative_path = file_path.delete_prefix("#{package_root}#{File::SEPARATOR}")
      next false if File.basename(relative_path) == ".DS_Store"
      next false if VOLATILE_PATH_SEGMENTS.any? { |segment| relative_path.split(File::SEPARATOR).include?(segment) }
      true
    end
  end

  def source_search_paths
    [ "lib", platform_dir, "pubspec.yaml", "pubspec.lock" ]
  end

  def local_dependency_roots
    @local_dependency_roots ||= LocalPathDependencyClosure.new(".").resolve
  end

  def hash_file
    ".deploy_#{platform_name}_hash"
  end

  def shell!(cmd)
    system(cmd) or raise "Command failed: #{cmd}"
  end

  # Retries once when Xcode's build engine (SWBBuildService) crashed during the
  # build. Xcode 27.2 segfaults opening build.db (a null error string in llbuild)
  # and the next build succeeds; the crash report is the authoritative signal.
  def flutter_build!(cmd)
    build_started_at = Time.now
    return if flutter_build(cmd)
    raise "Command failed: #{cmd}" unless xcode_build_service_crashed_since?(build_started_at)

    puts "✗ Xcode build service (SWBBuildService) crashed; retrying build once"
    raise "Command failed after Xcode build service crash: #{cmd}" unless flutter_build(cmd)
  end

  def flutter_build(cmd)
    XcodebuildErrorCapture.around do |capture, child_env|
      ok = system(child_env, cmd)
      capture.print_hidden_errors unless ok
      ok
    end
  end

  def xcode_build_service_crashed_since?(time)
    crash_reports = Dir.glob(File.expand_path('~/Library/Logs/DiagnosticReports/SWBBuildService-*.ips'))
    crash_reports.any? { |crash_report| File.mtime(crash_report) >= time }
  end
end

class MacosDeployer < Deployer
  private

  def deploy
    phase 'building'
    build_macos
    phase 'installing'
    copy_to_applications
    phase 'recording'
    save_hash
    phase 'done'
    puts finished_message
  end

  def install_existing_build
    copy_to_applications
  end

  def finished_message
    "✓ Installed to /Applications/#{app_name}.app"
  end

  def build_macos
    flutter_build! "flutter build macos --profile"
  end

  def copy_to_applications
    MacosInstall.new(app_name).run
  end

  def app_name      = File.basename(Dir.pwd)
  def platform_dir  = "macos"
  def platform_name = "macos"
end

class IosDeployer < Deployer
  private

  def deploy
    phase 'building'
    build_ios
    phase 'installing'
    install_to_device
    phase 'recording'
    save_hash
    phase 'done'
    puts finished_message
  end

  def install_existing_build
    IosInstall.new.run_existing_build
  end

  def finished_message
    "✓ Deployed to iPhone"
  end

  def build_ios
    # tree shaking: Release builds may otherwise fail because the health app uses
    # dynamically selected icons (or at least it did at one point).
    flutter_build! "flutter build ios --release --no-tree-shake-icons"
  end

  def install_to_device
    install = IosInstall.new
    attempt = install.run
    return if attempt.succeeded?
    raise "No target device found" if attempt.console_output.include?("The specified device was not found")

    install_after_clean_rebuild(install)
  end

  def install_after_clean_rebuild(install)
    puts "Install failed, retrying after clean rebuild..."
    clean_and_rebuild_ios
    after_clean = install.run_again
    return if after_clean.succeeded?

    raise "Install failed after clean rebuild"
  end

  def clean_and_rebuild_ios
    phase 'building'
    shell! "flutter clean"
    shell! "flutter pub get"
    save_dependency_manifest_hash
    build_ios
    phase 'installing'
  end

  def platform_dir  = "ios/Runner"
  def platform_name = "ios"
end

class MacosInstall
  def initialize(app_name)
    @app_name = app_name
  end

  def run
    built_app = Dir["build/macos/Build/Products/Profile/*.app"].first or raise "No .app bundle found"
    destination = "/Applications/#{@app_name}.app"
    FileUtils.rm_rf destination
    FileUtils.cp_r built_app, destination
  end
end

class IosInstall
  def run
    puts "Installing on iPhone..."
    run_again
  end

  def run_again
    install_with_retry(device_id)
  end

  def run_existing_build
    puts "Installing existing build on iPhone..."
    attempt = install_with_retry(device_id)
    return if attempt.succeeded?
    raise "No target device found" if attempt.console_output.include?("The specified device was not found")

    raise "Install failed"
  end

  private

  def device_id
    @device_id ||= find_device
  end

  def find_device
    line = `flutter devices`.lines.grep(/ios/i).reject { |l| l.include?("simulator") }.first
    raise "No physical iPhone connected" unless line
    id = line.split("•")[1]&.strip or raise "Could not parse device ID"
    puts "Found device: #{id}"
    id
  end

  # One retry after a failed first attempt. Each attempt's output is framed by
  # "── Install attempt N ──" and "✗ Install attempt N failed (exit E)" lines,
  # which Workbench reads (deploy_install_retries.dart) to keep and show the
  # first attempt's error instead of losing it in the log.
  def install_with_retry(id)
    first_attempt = IosInstallAttempt.new(id, number: 1).run
    return first_attempt if first_attempt.succeeded?

    puts "✗ Install attempt 1 failed (exit #{first_attempt.exit_status}); retrying in 3s"
    sleep 3
    IosInstallAttempt.new(id, number: 2).run
  end
end

class IosInstallAttempt
  attr_reader :console_output, :exit_status

  def initialize(device_id, number:)
    @device_id = device_id
    @number = number
    @console_output = ""
  end

  def run
    @console_output = +""
    puts "── Install attempt #{@number} ──"
    # Not `flutter install`: it uninstalls the old app first, which deletes the
    # app's data on the phone and resets its Apple Health access.
    built_app = Dir["build/ios/iphoneos/*.app"].first or raise "No .app bundle found"
    install_over_existing = ["xcrun", "devicectl", "device", "install", "app", "--device", @device_id, built_app]
    Open3.popen2e(*install_over_existing) do |_stdin, stdout_and_err, wait_thread|
      stdout_and_err.each do |line|
        print line
        $stdout.flush
        @console_output << line
      end
      status = wait_thread.value
      @succeeded = status.success?
      @exit_status = status.exitstatus
    end
    self
  end

  def succeeded?
    @succeeded
  end
end

if $PROGRAM_NAME == __FILE__
  force    = ARGV.delete("--force") || ARGV.delete("-f")
  from_install = ARGV.delete("--from-install")
  print_source_hash = ARGV.delete("--print-source-hash")
  platform = ARGV.first

  abort "Usage: #{$0} <macos|ios> [--force|-f] [--from-install]" unless %w[macos ios].include?(platform)

  deployer = platform == "ios" ? IosDeployer.new(force: force, from_install: from_install) : MacosDeployer.new(force: force, from_install: from_install)

  begin
    if print_source_hash
      puts deployer.source_hash
    else
      deployer.run
    end
  rescue => error
    abort error.message
  end
end
