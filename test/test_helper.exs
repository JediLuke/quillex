# Configure Quillex to use :edit mode for spex tests (notepad-style editing)
Application.put_env(:quillex, :default_buffer_mode, :edit)

ExUnit.start()

# What bisecting left behind, and it is only ever a scratch folder's.
ExUnit.after_suite(fn _result -> Quillex.TestHelpers.ScratchRepo.cleanup_bisects() end)
