import type { Result } from "@gas-connect/contracts";
import type { Operation, Input, Output } from "@gas-connect/contracts/operations";

export type { Operation, Input, Output };
type Adapter<K extends Operation> = { [P in K]: (args: Input<P>) => Promise<Result<Output<P>>> };
export type SchedulerOperation = "release_due_scheduled_orders" | "flag_missed_pickup_windows";
export type BackendAdapter = Adapter<Exclude<Operation, SchedulerOperation>>;
export type SchedulerAdapter = Adapter<SchedulerOperation>;
