require 'tmpdir'
require 'pi_maker/cli'
require 'pi_maker/commands/boot/flash'

RSpec.describe PiMaker::DiskManagement::FlashingOperation do
  around do |example|
    Dir.mktmpdir do |dir|
      @image = File.join(dir, 'test image')
      File.write(@image, 'image')
      @target = File.join(dir, 'test target')
      @disk = Struct.new(:raw_disk_path).new(@target)
      example.run
    end
  end

  # Replace only the privileged executable. Exercise real pipes and exit status.
  def simulate_writer(script)
    expect(Open3).to receive(:popen2e).with(
      'sudo', 'dd', 'bs=1048576', "if=#{@image}", "of=#{@target}"
    ).and_wrap_original do |original, *|
      original.call(RbConfig.ruby, '-e', script, @target)
    end
  end

  it 'waits for exit even after the writer produces output' do
    simulate_writer('warn "writing"; sleep 0.01 until File.exist?(ARGV.first)')
    operation = described_class.new(image_path: @image, disk: @disk)
    expect(operation.finished?).to be_nil
    operation.call
    expect(operation.finished?).to be(false)
    File.write(@target, '')
    expect(operation.wait).to be_success
    expect(operation.finished?).to be(true)
  end

  [false, true].each do |interactive|
    [0, 1].each do |exit_code|
      it "reports writer exit #{exit_code} with interactive=#{interactive}" do
        simulate_writer("warn 'writer diagnostic'; exit #{exit_code}")
        command = PiMaker::Commands::Boot::Flash.new(image: @image, interactive: interactive)
        allow(command).to receive(:interpret_device_arg).and_return(@disk)
        allow(command).to receive(:sudo_request)
        display = spy('display')
        allow(command).to receive_messages(prompt: display, spinner: display)

        if exit_code.zero?
          command.execute
          expect(display).to have_received(interactive ? :success : :say)
        else
          expect { command.execute }.to raise_error(PiMaker::CLI::Error, /writer diagnostic/)
          expect(display).not_to have_received(:success)
          expect(display).not_to have_received(:say)
          expect(display).to have_received(:error) if interactive
        end
      end
    end
  end
end
