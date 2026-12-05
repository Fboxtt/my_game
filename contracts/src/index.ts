export * from './types';
export * from './events';
export * from './services';
export * from './schemas';
export * from './data';

/**
 * 契约版本号。任何破坏性改动（删字段、改语义、改类型）必须升主版本号；
 * 新增字段、新增事件、新增可选属性升次版本号。
 * 模块在 package.json 的 peerDependencies 里声明自己依赖的版本范围，
 * 集成测试会校验是否与当前契约版本兼容。
 */
export const CONTRACT_VERSION = '1.0.0';
