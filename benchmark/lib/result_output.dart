class ResultOutput {
  const ResultOutput(Map<String, String> settings);

  void record(Map<String, Object> trial) {}

  Future<void> finish({required bool success}) async {}
}
