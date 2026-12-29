// SPDX-License-Identifier: GPL-2.0-only
/* W603E V2 #14: the vendor BQ supply does not notify the SBS battery.
 * Reading SBS status alone updates only its cache, not its LED triggers.
 * Publish transitions through the power-supply core (also updates UPower).
 * No GPIO, charging controls, synthetic cable events or BQ private state.
 */
#include <linux/module.h>
#include <linux/of.h>
#include <linux/power_supply.h>
#include <linux/suspend.h>
#include <linux/workqueue.h>

static void sample_battery(struct work_struct *work);
static DECLARE_DELAYED_WORK(sample_work, sample_battery);
static atomic_t last_status = ATOMIC_INIT(-1);

static void sample_battery(struct work_struct *work)
{
	struct power_supply *sbs = power_supply_get_by_name("sbs-0-000b");
	union power_supply_propval status;

	if (sbs) {
		if (!power_supply_get_property(sbs, POWER_SUPPLY_PROP_STATUS, &status) &&
		    atomic_xchg(&last_status, status.intval) != status.intval)
			power_supply_changed(sbs);
		power_supply_put(sbs);
	}
	/* End of charge can occur with no cable edge or RK817 SOC change.
	 * Do not overwrite an earlier check queued while we were sampling.
	 */
	queue_delayed_work(system_freezable_power_efficient_wq, &sample_work,
			   15 * HZ);
}

static void sample_after_settle(void)
{
	mod_delayed_work(system_freezable_power_efficient_wq, &sample_work,
			 msecs_to_jiffies(500));
}

static int supply_event(struct notifier_block *nb, unsigned long evt, void *data)
{
	struct power_supply *psy = data;

	/* Never feed an SBS event back into its own notification path. */
	if (evt == PSY_EVENT_PROP_CHANGED &&
	    (!strcmp(psy->desc->name, "rk817-battery") ||
	     !strcmp(psy->desc->name, "bq25700-charger")))
		sample_after_settle();
	return NOTIFY_DONE;
}

static int pm_event(struct notifier_block *nb, unsigned long evt, void *data)
{
	if (evt == PM_POST_SUSPEND) {
		atomic_set(&last_status, -1);
		sample_after_settle();
	}
	return NOTIFY_DONE;
}

static struct notifier_block supply_nb = { .notifier_call = supply_event };
static struct notifier_block pm_nb = { .notifier_call = pm_event };

static int __init w603e_sbs_init(void)
{
	struct device_node *bq;
	u32 revision;
	int ret;

	if (!of_device_is_compatible(of_root, "zte,w603e-mh"))
		return -ENODEV;
	bq = of_find_compatible_node(NULL, NULL, "ti,bq25703");
	if (!bq)
		return -ENODEV;
	ret = of_property_read_u32(bq, "board-version", &revision);
	of_node_put(bq);
	if (ret || revision != 2)
		return -ENODEV;
	ret = register_pm_notifier(&pm_nb);
	if (ret)
		return ret;
	ret = power_supply_reg_notifier(&supply_nb);
	if (ret) {
		unregister_pm_notifier(&pm_nb);
		disable_delayed_work_sync(&sample_work);
		return ret;
	}
	sample_after_settle();
	return 0;
}

static void __exit w603e_sbs_exit(void)
{
	power_supply_unreg_notifier(&supply_nb);
	unregister_pm_notifier(&pm_nb);
	disable_delayed_work_sync(&sample_work);
}
module_init(w603e_sbs_init);
module_exit(w603e_sbs_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("W603E V2: refresh SBS battery events and charging LEDs");
