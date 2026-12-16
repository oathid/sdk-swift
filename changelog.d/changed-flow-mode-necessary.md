- Breaking: the SDK does not decode a flow object without the member `mode`. Then the
  call gives `DecodingError`. The contract makes `mode` necessary. Before this change,
  the SDK used `native` when the flow object did not have `mode`.
