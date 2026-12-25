pub const unlock_features: Table(P_UnlockFeature, .id) = .init(@import("p_unlockfeaturetable"));
pub const platform_guides: Table(P_GuidePlatform, .id) = .init(@import("p_guideplatformtable"));
pub const world_skill_tree_nodes: Table(P_WorldSkillTreeNode, .id) =
    .init(@import("p_worldskilltreenodetable"));
pub const characters: Table(P_Character, .id) = .init(@import("p_charactertable"));
pub const develop_attributes: Table(P_DevelopAttribute, .id) =
    .init(@import("p_developattributetable"));
pub const level_up_templates: Table(P_LevelUpTemplate, .id) =
    .init(@import("p_leveluptemplatetable"));

pub const P_UnlockFeature = struct {
    /// ID
    id: u32,
    /// 客户端系统枚举
    client_system_type: ?i32 = null,
    /// 服务器系统枚举
    server_system_type: ?i32 = null,
    /// 系统名称
    feature_name: ?u64 = null,
    /// 解锁系统的ICON
    finish_icon: ?[]const u8 = null,
    /// LevelB标题
    level_b_title: ?u64 = null,
    /// 完成时，显示的提示文本
    finish_desc: ?u64 = null,
    /// 解锁弹窗
    popup: i32,
    /// 首次解锁红点
    need_red_dot: bool,
    /// 事件枚举解锁所需，取交集
    sub_type1: i32,
    /// 完成所需进度
    need_count1: u64,
    /// 参数
    args1: []const []const u8,
    /// 事件枚举
    sub_type2: ?i32 = null,
    /// 完成所需进度
    need_count2: ?u64 = null,
    /// 参数
    args2: []const []const u8,
    /// 事件枚举
    sub_type3: ?i32 = null,
    /// 完成所需进度
    need_count3: ?u64 = null,
    /// 参数
    args3: []const []const u8,
    /// B区解锁弹窗，点击查看时的跳转界面JumpID
    jump_id: ?u32 = null,
};

pub const P_GuidePlatform = struct {
    /// 引导总ID
    id: u32,
    /// 引导激活序列
    guide_active_sequence: ?u32 = null,
    /// 键鼠初始引导步骤ID
    guide_id_pc: ?u32 = null,
    /// 移动端初始引导步骤ID
    guide_id_mobile: ?u32 = null,
    /// 手柄初始引导步骤ID
    guide_id_gamepad: ?u32 = null,
    /// 被动触发
    is_passively: ?u32 = null,
    /// 存本地
    is_save_local: ?u32 = null,
    /// 关键引导(所有步骤不会超时)
    is_key_guide: ?u32 = null,
    /// 要求判断启用的系统(默认为空）
    enable_system_function_type: ?u32 = null,
    /// 依赖的系统(默认为空）
    dependent_group: []const []const u8,
    /// 引导delay时间
    delay_time: ?f32 = null,
    /// 条件解锁类型
    guide_unlock_type: ?i32 = null,
    /// 触发条件1
    event_type1: ?i32 = null,
    /// 触发条件参数1
    event_args1: ?[]const u8 = null,
    /// 触发条件2
    event_type2: ?i32 = null,
    /// 触发条件参数2
    event_args2: ?[]const u8 = null,
    /// 触发条件3
    event_type3: ?i32 = null,
    /// 触发条件参数3
    event_args3: ?[]const u8 = null,
};

pub const P_WorldSkillTreeNode = struct {
    /// 主键
    id: u32,
    /// 技能树类型
    tree_type: i32,
    /// 前置节点ID列表
    prerequisite_i_ds: []const u32,
    /// 前置节点所需等级，与PrerequisiteIDs一一对应
    prerequisite_levels: []const u32,
    /// 多前置节点关系0/不配=或，1=与
    prerequisite_relation: ?u32 = null,
    /// 节点解锁条件P_UnlockConditionTable
    node_unlock_condition: ?u32 = null,
    /// 节点名字
    node_name: ?u64 = null,
    /// 世界观描述（可不配）
    world_description: ?u64 = null,
    /// 节点图标
    node_icon: ?[]const u8 = null,
    /// 节点图标_不可激活
    node_icon_inactive: ?[]const u8 = null,
    /// 节点图标_待激活
    node_icon_pending: ?[]const u8 = null,
    /// 节点显示类型（1=起点，2=核心，3=基础）
    node_display_type: ?u32 = null,
    /// 节点类型名称
    node_type_name: ?u64 = null,
    /// 节点所处坐标（X坐标和Y坐标，用#分隔）
    node_location: []const i32,
    /// 节点教学视频（视频和图片可以不填）
    guide_video: ?[]const u8 = null,
    /// 节点教学图片←与视频都有配置，优先视频
    guide_pic: ?[]const u8 = null,
};

pub const P_Character = struct {
    /// 角色ID
    id: u32,
    /// 角色身份（枚举）
    identity_type: i32,
    /// 元素类型（枚举）
    element_type: i32,
    /// 稀有度（枚举）
    rare_type: i32,
    /// 基础属性组，索引到 P_DevelopAttributeTable
    develop_attribute_id: u32,
    /// 固有属性组，索引到FixedAttributeTable
    fixed_attribute_id: u32,
    /// 突破模板
    break_up_template_id: u32,
    /// 同卡命座道具
    awaken_item_id: u32,
    /// 初始液银生物
    init_silver_creature: ?u32 = null,
    /// 首次获得角色时发放道具
    unlock_gain_items: []const u32,
    /// 角色性别（枚举）
    gender_type: i32,
    /// 默认皮肤ID
    default_skin_id: u32,
};

pub const P_DevelopAttribute = struct {
    /// 基础属性组ID
    id: u32,
    /// 生命值最终值
    maxhp: i32,
    /// 攻击力变化量
    atk: i32,
    /// 防御力变化量
    def: i32,
    /// 暴击率(万分比)
    atk_critical_chance: i32,
    /// 暴击伤害(万分比)
    atk_critical_damage: i32,
    /// 暴击伤害抵抗
    def_critical_damage_res: i32,
    /// 液滴获取效率
    blood_absorption_efficiency: i32,
    /// 治疗加成
    atk_heal_add_rate: i32,
    /// 受治疗加成
    def_heal_add_rate: i32,
    /// 无视防御力
    atk_ignore_target_defence: i32,
    /// 斩击精通
    atk_slash_spec: i32,
    /// 打击精通
    atk_strike_spec: i32,
    /// 穿刺精通
    atk_pierce_spec: i32,
    /// 火焰元素精通
    atk_fire_spec: i32,
    /// 冰元素精通
    atk_ice_spec: i32,
    /// 雷元素精通
    atk_thunder_spec: i32,
    /// 重力元素精通
    atk_gravity_spec: i32,
    /// 辐射元素精通
    atk_radiation_spec: i32,
    /// 血液反应精通
    atk_burst_spec: i32,
    /// 部位破坏效果
    atk_body_part_break_add_rate: i32,
    /// 击破增势
    atk_pursue_break_def: i32,
    /// 蓄势效能
    atk_pursue_catalyst: i32,
    /// 谐振爆发
    atk_abn_elem_master: i32,
    /// 火增伤
    atk_fire_damage_add_rate: i32,
    /// 冰增伤
    atk_ice_damage_add_rate: i32,
    /// 雷增伤
    atk_thunder_damage_add_rate: i32,
    /// 重力增伤
    atk_gravity_damage_add_rate: i32,
    /// 辐射增伤
    atk_radiation_damage_add_rate: i32,
    /// 奇技增伤
    atk_silver_damage_add_rate: i32,
    /// 锈蚀增伤
    atk_black_iron_damage_add_rate: i32,
    /// 充能效率
    liquid_absorb_rate: i32,
    /// 异常累积效率
    atk_abn_elem_accum_efficiency: i32,
    /// 眩晕增伤
    atk_non_break_damage: i32,
    /// 多重概率
    atk_abn_critical_chance: i32,
    /// 多重倍率
    atk_abn_critical_damage: i32,
};

pub const P_LevelUpTemplate = struct {
    /// 唯一主键列
    id: u32,
    /// 突破等级
    break_level: u32,
    /// 等级
    level: u32,
    /// 最大生命值增幅比例（万分比）
    scale_maxhp: u32,
    /// 攻击力增幅比例（万分比）
    scale_atk: u32,
    /// 防御力增幅比例（万分比）
    scale_def: u32,
};

pub fn getLevelUpTemplate(options: struct {
    level: u32,
    break_level: u32,
}) ?*const P_LevelUpTemplate {
    const id = options.level + options.break_level;
    if (level_up_templates.get(id)) |template| {
        if (template.level == options.level and
            template.break_level == options.break_level)
        {
            return template;
        }
    }

    return null;
}

fn Table(comptime Item: type, comptime key_field: @EnumLiteral()) type {
    return struct {
        items: []const Item,

        const key_name = @tagName(key_field);

        fn init(items: []const Item) @This() {
            return .{ .items = items };
        }

        pub fn get(table: *const @This(), key: @FieldType(Item, key_name)) ?*const Item {
            // TODO: contiguous array of keys
            for (table.items) |*item| {
                if (@field(item, key_name) == key) return item;
            }

            return null;
        }
    };
}
