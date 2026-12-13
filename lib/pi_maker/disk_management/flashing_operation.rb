require 'open3'

module PiMaker
  module DiskManagement
    # Wraps a pipe running dd to write the image to the SD card
    class FlashingOperation
      WriteError = Class.new(StandardError)

      # The image being flashed
      attr_reader :image_path
      # The disk to flash to
      attr_reader :disk
      # The operation in progress
      attr_reader :pipe

      # Creates a new instance and runs #call on it
      def self.start(opts = {})
        new(opts).call
      end

      # Takes in +opts+ for image_path and disk
      def initialize(opts = {})
        @image_path = File.absolute_path(opts.fetch(:image_path))
        @disk = opts.fetch(:disk)
      end

      # Creates pipe running dd and returns the instance with the pipe running
      def call
        raise Errno::ENOENT, 'Image does not exist' unless File.exist?(image_path)

        stdin, @pipe, @process = Open3.popen2e(
          'sudo', 'dd', 'bs=1048576', "if=#{image_path}", "of=#{disk.raw_disk_path}"
        )
        stdin.close
        @output = Thread.new(pipe) do |stream|
          begin
            stream.read
          ensure
            stream.close
          end
        end
        self
      end

      # Whether the writer has exited.
      def finished?
        @process && !@process.alive?
      end

      # Wait for the write and surface any diagnostic from the writer.
      def wait
        status = @process.value
        diagnostic = @output.value.strip
        raise WriteError, "Image write failed (#{status}): #{diagnostic}" unless status.success?

        status
      end
    end
  end
end
