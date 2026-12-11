/** JSON 的显式 ArkTS 类型；嵌套结构由解析函数逐层校验。 */
export type JsonValue = Object | string | number | boolean | null | undefined;
export type JsonObject = Record<string, JsonValue>;
