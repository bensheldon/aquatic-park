# The steps of bin/ci, run from api/. Run it before pushing: when every step passes, it signs off
# the commit on GitHub ("signoff" status), so a pull request shows that its checks passed.
CI.run do
  step "API: specs", "bin/rspec"
  step "API: build the site from the test data", "rm -rf tmp/ci-data build && DATA_PATH=tmp/ci-data bin/rails data:fake && DATA_PATH=tmp/ci-data bin/parklife build && test -s build/v1/latest.json"
  step "iOS: generate the project", "cd ../ios && xcodegen generate"
  step "iOS: unit and UI tests",
       "cd ../ios && xcodebuild test -quiet -project AquaticPark.xcodeproj -scheme AquaticPark " \
       "-destination 'platform=iOS Simulator,name=iPhone 18 Pro'"

  if success?
    step "Signoff: all checks passed", "gh signoff"
  else
    failure "Signoff: a check failed, so this commit isn't signed off.", "Fix it and run bin/ci again."
  end
end
