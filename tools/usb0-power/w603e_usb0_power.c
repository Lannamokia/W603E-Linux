// SPDX-License-Identifier: GPL-2.0-only
/* W603E V2, vendor 6.12: USB0 host role does not imply BQ reverse power.
 * The port already has 5 V. On battery, enabling boost makes AC_STAT=1
 * with ACOK low, so the BQ driver continuously rearms an asserted IRQ.
 * Keep the PHY state and DWC3 USB_HOST chain intact. The BQ25703 driver
 * is the sole listener on this board's separate VBUS_EN chain. Never
 * swallow a disable, or a USB/BC charger detection notification.
 */
#include <linux/extcon.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/power_supply.h>

static struct extcon_dev *phy;

static int usb0_vbus_event(struct notifier_block *nb, unsigned long on, void *data)
{
	return on ? NOTIFY_STOP : NOTIFY_DONE;
}

static struct notifier_block usb0_nb = {
	.notifier_call = usb0_vbus_event,
	.priority = 1, /* before the vendor driver's default priority */
};

static int __init w603e_usb0_init(void)
{
	struct power_supply *bq;
	struct device *dev;
	u32 revision;
	int ret = -ENODEV;

	if (!of_device_is_compatible(of_root, "zte,w603e-mh"))
		return -ENODEV;
	bq = power_supply_get_by_name("bq25700-charger");
	if (!bq)
		return -ENODEV;
	dev = bq->dev.parent;
	if (!dev || !of_device_is_compatible(dev->of_node, "ti,bq25703") ||
	    of_property_read_u32(dev->of_node, "board-version", &revision) ||
	    revision != 2)
		goto out;
	phy = extcon_get_edev_by_phandle(dev, 0);
	if (IS_ERR_OR_NULL(phy) || phy != extcon_get_extcon_dev("fe8a0000.usb2-phy"))
		goto out;
	/* Load before forcing host. Never switch a live bus or a power rail. */
	if (extcon_get_state(phy, EXTCON_USB_VBUS_EN) != 0) {
		ret = -EBUSY;
		goto out;
	}
	ret = extcon_register_notifier(phy, EXTCON_USB_VBUS_EN, &usb0_nb);
out:
	power_supply_put(bq);
	return ret;
}

static void __exit w603e_usb0_exit(void)
{
	extcon_unregister_notifier(phy, EXTCON_USB_VBUS_EN, &usb0_nb);
}
module_init(w603e_usb0_init);
module_exit(w603e_usb0_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("W603E V2: decouple USB0 host from BQ25703 OTG boost");
