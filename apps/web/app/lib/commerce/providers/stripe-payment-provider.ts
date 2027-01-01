import type Stripe from "stripe"
import type { CommercePaymentProvider } from "./payment-provider"
import type {
  CommerceProviderResult,
  CreatePaymentSessionInput,
  PaymentSessionResult,
} from "./types"

type StripeCheckoutClient = Pick<Stripe, "checkout">

type StripeCommerceConfig = Readonly<{
  providerAccountRef: string
  successUrl: string
  cancelUrl: string
}>

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function validRedirect(value: string): boolean {
  try {
    const url = new URL(value)

    return (
      !url.username &&
      !url.password &&
      (
        url.protocol === "https:" ||
        (
          url.protocol === "http:" &&
          ["localhost", "127.0.0.1"].includes(url.hostname)
        )
      )
    )
  } catch {
    return false
  }
}

export class StripeCommercePaymentProvider
  implements CommercePaymentProvider
{
  readonly provider = "stripe"

  private readonly client: StripeCheckoutClient
  private readonly config: StripeCommerceConfig

  constructor(
    client: StripeCheckoutClient,
    config: StripeCommerceConfig,
  ) {
    this.client = client
    this.config = config
  }

  async createPaymentSession(
    input: CreatePaymentSessionInput,
  ): Promise<CommerceProviderResult<PaymentSessionResult>> {
    const { context, amount, orderId, operationKey } = input

    if (
      context.environment !== "test" ||
      context.providerAccountRef !== this.config.providerAccountRef ||
      !/^acct_[a-zA-Z0-9]+$/.test(context.providerAccountRef) ||
      !UUID.test(context.organizationId) ||
      !UUID.test(orderId) ||
      !UUID.test(operationKey) ||
      amount.currency !== "USD" ||
      !Number.isSafeInteger(amount.amountCents) ||
      amount.amountCents < 50 ||
      amount.amountCents > 99999999 ||
      !validRedirect(this.config.successUrl) ||
      !validRedirect(this.config.cancelUrl)
    ) {
      return {
        status: "rejected",
        code: "invalid_checkout_configuration",
      }
    }

    try {
      const session = await this.client.checkout.sessions.create(
        {
          mode: "payment",
          allowed_payment_method_types: ["card"],
          client_reference_id: orderId,
          success_url: this.config.successUrl,
          cancel_url: this.config.cancelUrl,
          metadata: {
            application: "coffeeshop_commerce",
            organization_id: context.organizationId,
            order_id: orderId,
            operation_key: operationKey,
            environment: "test",
          },
          line_items: [
            {
              quantity: 1,
              price_data: {
                currency: "usd",
                unit_amount: amount.amountCents,
                product_data: {
                  name: "Commerce order",
                },
              },
            },
          ],
        },
        {
          idempotencyKey:
            `commerce:v1:${context.organizationId}:${operationKey}`,
        },
      )

      if (
        session.livemode !== false ||
        session.mode !== "payment" ||
        session.status !== "open" ||
        session.amount_total !== amount.amountCents ||
        session.currency !== "usd" ||
        session.client_reference_id !== orderId ||
        !session.id.startsWith("cs_test_") ||
        !session.url
      ) {
        return {
          status: "uncertain",
          code: "unexpected_checkout_response",
        }
      }

      const checkoutUrl = new URL(session.url)

      if (
        checkoutUrl.protocol !== "https:" ||
        checkoutUrl.hostname !== "checkout.stripe.com" ||
        checkoutUrl.username ||
        checkoutUrl.password
      ) {
        return {
          status: "uncertain",
          code: "unexpected_checkout_url",
        }
      }

      return {
        status: "accepted",
        data: {
          providerSessionRef: session.id,
          checkoutUrl: session.url,
        },
      }
    } catch {
      return {
        status: "uncertain",
        code: "stripe_checkout_unconfirmed",
      }
    }
  }
}
