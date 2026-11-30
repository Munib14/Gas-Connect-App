import type { BackendAdapter, Input, Output, Operation } from "@gas-connect/api-client";
import type { Result } from "@gas-connect/contracts";

const availabilityMock: Pick<BackendAdapter, "list_pickup_availability"> = {
  async list_pickup_availability(_args) {
    return { ok: true, data: { items: [], next_cursor: null } };
  },
};

// The consumer contract must keep scheduler capabilities out of mobile/web adapters.
type Assert<T extends true> = T;
type ClientBoundary = Assert<"release_due_scheduled_orders" extends keyof BackendAdapter ? false : true>;
type ClientSignature<K extends keyof BackendAdapter & Operation> =
  (args: Input<K>) => Promise<Result<Output<K>>>;
type ReceiptSignature = Assert<BackendAdapter["confirm_customer_receipt"] extends ClientSignature<"confirm_customer_receipt"> ? true : false>;
