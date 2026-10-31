import { Purchases, ErrorCode } from '@revenuecat/purchases-js';
import { createRevenueCatBridge } from '../../../web/commerce/revenuecat_bridge.mjs';
window.WaddleRevenueCat = createRevenueCatBridge({ Purchases, ErrorCode });
